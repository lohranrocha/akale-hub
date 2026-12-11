import AppKit
import StarHubCore
import SwiftUI

/// O rascunho fica no `AppModel`: trocar de aba ou de projeto não perde o texto.
struct ContextDraft: Equatable {
    var original: String
    var text: String
    var isDirty: Bool { text != original }
}

struct ContextEditorView: View {
    let model: AppModel
    let project: ProjectSummary
    @State private var problem: ContextSaveError?
    /// Abre para ler; escrever é um clique.
    @State private var editing = false

    var body: some View {
        Group {
            if let draft = model.drafts[project.url] {
                editor(draft)
            } else {
                Text("Sem hub/contexto.md").foregroundStyle(Theme.muted).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: project.url) {
            editing = false
            model.loadDraft(project)
        }
        .alert(
            title, isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } }), presenting: problem
        ) { problem in
            switch problem {
            case .conflict:
                Button("Recarregar do disco", role: .destructive) { model.loadDraft(project, discarding: true) }
                Button("Manter meu texto", role: .cancel) {}
            case .generatedEdited:
                Button("Sobrescrever", role: .destructive) { save(overwriteEdited: true) }
                Button("Copiar conteúdo editado") { copy(problem) }
                Button("Cancelar", role: .cancel) {}
            case .writeFailed:
                Button("OK") {}
            }
        } message: { problem in
            Text(message(problem))
        }
    }

    private func editor(_ draft: ContextDraft) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("hub/contexto.md").font(Theme.mono)
                Spacer()
                Circle().fill(draft.isDirty ? Theme.warning : Theme.success).frame(width: 6, height: 6)
                Text(draft.isDirty ? "Não salvo" : "Sincronizado")
                    .font(Theme.small)
                    .foregroundStyle(draft.isDirty ? Theme.warning : Theme.success)
            }
            .padding(10)
            if editing {
                MarkdownEditor(text: Binding(
                    get: { model.drafts[project.url]?.text ?? "" },
                    set: { model.drafts[project.url]?.text = $0 }))
                    .id(project.url)
            } else {
                MarkdownView(text: draft.text).id(project.url)
            }
            HStack {
                Text("Gera CLAUDE e AGENTS").lineLimit(1).help("Salvar atualiza CLAUDE.md e AGENTS.md").font(Theme.small).foregroundStyle(Theme.subtle)
                Spacer()
                Button(editing ? "Ver formatado" : "Editar") { editing.toggle() }
                    .keyboardShortcut("e")
                    .buttonStyle(HubButtonStyle(active: editing))
                Button("Salvar") { save() }
                    .keyboardShortcut("s")
                    .buttonStyle(HubButtonStyle())
                    .disabled(!draft.isDirty)
            }
            .padding(10)
        }
    }

    private func save(overwriteEdited: Bool = false) {
        do {
            try model.saveDraft(project, overwriteEdited: overwriteEdited)
        } catch {
            problem = error
        }
    }

    private var title: String {
        switch problem {
        case .conflict: "O contexto mudou em disco"
        case .generatedEdited: "Arquivos gerados foram editados à mão"
        default: "Não foi possível salvar"
        }
    }

    private func message(_ problem: ContextSaveError) -> String {
        switch problem {
        case .conflict:
            "Alguém (talvez uma IA) alterou o contexto.md depois que você abriu. Nada foi gravado."
        case .generatedEdited(let files):
            "\(files.map(\.name).joined(separator: " e ")) mudou fora do Akale Hub. Nada foi gravado. "
                + "Para não perder, copie o conteúdo e leve o que quiser para o contexto antes de sobrescrever."
        case .writeFailed(let name):
            "Falha ao gravar \(name)."
        }
    }

    private func copy(_ problem: ContextSaveError) {
        guard case .generatedEdited(let files) = problem else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(
            files.map { "== \($0.name) ==\n\($0.content)" }.joined(separator: "\n"), forType: .string)
    }
}
