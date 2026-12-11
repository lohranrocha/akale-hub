import StarHubCore
import SwiftUI

struct SaveSessionSheet: View {
    let model: AppModel
    let project: ProjectSummary
    @Environment(\.dismiss) private var dismiss
    @State private var preview: SessionSaver.Preview?
    @State private var result: SessionSaver.Result?
    @State private var message = ""
    @State private var remote = ""
    @State private var includeRisky = false
    @State private var error: String?
    @State private var saving = false
    @State private var creatingRepository = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Salvar sessão · \(project.name)").font(.headline)
            if let result {
                outcome(result)
            } else if let preview {
                form(preview)
            } else if error == nil {
                ProgressView()
            }
            if let error {
                Text(error).foregroundStyle(Theme.warning).textSelection(.enabled)
            }
            HStack {
                Spacer()
                Button(result == nil ? "Cancelar" : "Fechar", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(saving)
                if result == nil {
                    Button(saving ? "Salvando…" : "Salvar", action: save)
                        .keyboardShortcut(.defaultAction)
                        .disabled(!canSave)
                }
            }
        }
        .padding(20)
        .frame(width: 520)
        .interactiveDismissDisabled(saving)
        .task { await load() }
        .sheet(isPresented: $creatingRepository) {
            NewRepositorySheet(model: model, project: project) {
                Task { await load() }
            }
        }
    }

    private var canSave: Bool {
        guard let preview, !saving else { return false }
        return preview.riskyPaths.isEmpty || includeRisky
    }

    @ViewBuilder
    private func form(_ preview: SessionSaver.Preview) -> some View {
        Text(summary(preview)).foregroundStyle(.secondary)
        if let destination = preview.destination {
            Text("Vai para \(SessionSaver.redacted(destination))").font(Theme.mono).foregroundStyle(.secondary).textSelection(.enabled)
        }
        if !preview.files.isEmpty {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    ForEach(preview.files) { file in
                        HStack {
                            Text(file.path).font(.system(.callout, design: .monospaced))
                            if let risk = file.risk { Text(risk).foregroundStyle(Theme.warning) }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 180)
            TextField("Mensagem (opcional)", text: $message)
        }
        if !preview.riskyPaths.isEmpty {
            Toggle("Incluir também os arquivos marcados. O que vai para o GitHub fica no histórico.", isOn: $includeRisky)
        }
        if model.drafts[project.url]?.isDirty == true {
            Text("O contexto tem texto não salvo, que não vai entrar.").foregroundStyle(Theme.warning)
        }
        if !preview.hasRemote {
            Button("Criar repositório no GitHub…") { creatingRepository = true }
                .disabled(saving)
            TextField("Ou use um que já existe", text: $remote, prompt: Text("https://github.com/voce/projeto.git"))
            Text("Sem repositório, a sessão é salva só no Mac.").foregroundStyle(.secondary)
        }
    }

    private func summary(_ preview: SessionSaver.Preview) -> String {
        let files = switch preview.files.count {
        case 0: "nenhum arquivo alterado"
        case 1: "1 arquivo alterado"
        default: "\(preview.files.count) arquivos alterados"
        }
        return "Branch \(preview.branch) · \(files) · commits a enviar: \(preview.pendingCommits)"
    }

    @ViewBuilder
    private func outcome(_ result: SessionSaver.Result) -> some View {
        switch result.commit {
        case .committed(let hash): Label("Commit criado (\(hash))", systemImage: "checkmark.circle")
        case .nothingToCommit: Label("Nada novo para commitar", systemImage: "minus.circle")
        }
        switch result.push {
        case .pushed: Label("Enviado ao GitHub", systemImage: "checkmark.circle")
        case .nothingToPush: Label("O GitHub já está em dia", systemImage: "checkmark.circle")
        case .noRemote: Label("Salvo só no Mac: falta o repositório no GitHub", systemImage: "exclamationmark.triangle")
        case .failed(let reason):
            Label("Não foi enviado. O commit está no Mac; salve de novo para tentar.", systemImage: "xmark.circle")
                .foregroundStyle(Theme.warning)
            Text(reason).font(.callout).textSelection(.enabled)
        }
    }

    private func load() async {
        do {
            preview = try await model.saver.preview(project.url)
        } catch {
            self.error = describe(error)
        }
    }

    private func save() {
        guard let preview else { return }
        saving = true
        error = nil
        Task {
            do {
                var destination = preview.destination
                if destination == nil, !remote.isEmpty {
                    try await model.saver.setRemote(remote, in: project.url)
                    let updated = try await model.saver.preview(project.url)
                    // A configuração do git pode trocar o endereço digitado: aí a pessoa confirma.
                    guard updated.destination == remote.trimmingCharacters(in: .whitespacesAndNewlines) else {
                        self.preview = updated
                        saving = false
                        error = "O git vai enviar para outro endereço, mostrado acima. Confira e salve de novo."
                        return
                    }
                    destination = updated.destination
                }
                result = try await model.saveSession(
                    project, message: message, approved: includeRisky ? preview.approval : [],
                    destination: destination)
                await model.refreshGit()
            } catch {
                self.error = describe(error)
                // A situação pode ter mudado; mostra a lista atual.
                includeRisky = false
                self.preview = (try? await model.saver.preview(project.url)) ?? preview
            }
            saving = false
        }
    }

    private func describe(_ error: Error) -> String {
        (error as? GitError)?.message ?? error.localizedDescription
    }
}
