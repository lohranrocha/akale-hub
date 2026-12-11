import StarHubCore
import SwiftUI

struct TopBar: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 8) {
                AppLogo(size: 24)
                Text("Akale Hub").font(.system(size: 13, weight: .semibold))
                Spacer()
            }
            // Espaço dos botões da janela.
            .padding(.leading, 82)
            .frame(width: 233)

            if let project = model.project, !model.showingProviders {
                tabs(project)
                Spacer(minLength: 8)
                trailing(project)
            } else {
                Spacer()
            }
        }
        .padding(.trailing, 12)
        .frame(height: 46)
        .background(Theme.chrome)
    }

    private func tabs(_ project: ProjectSummary) -> some View {
        @Bindable var model = model
        return HStack(spacing: 6) {
            tab(selected: model.selectedKind == nil) { model.select(nil) } label: {
                Image(systemName: "rectangle.split.3x1")
                Text("Quadro")
            }
            Hairline(vertical: true).frame(height: 18).padding(.horizontal, 2)
            ForEach(model.store.sessions(of: project.url)) { session in
                HStack(spacing: 0) {
                    tab(selected: model.selectedKind == session.id.kind) { model.select(session.id.kind) } label: {
                        Emblem(kind: session.id.kind)
                        Text(shortName(session.id.kind))
                        Circle()
                            .fill(session.isRunning ? Theme.success : Theme.warning)
                            .frame(width: 5, height: 5)
                    }
                    Button { model.requestClose(session) } label: {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).padding(5).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.subtle)
                    .help("Fechar")
                }
            }
            Button { model.showingNewSession = true } label: {
                Label("Nova sessão", systemImage: "plus").padding(.horizontal, 8).padding(.vertical, 6).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.muted)
            .popover(isPresented: $model.showingNewSession, arrowEdge: .bottom) {
                NewSessionMenu(model: model, project: project)
            }
        }
        .lineLimit(1)
    }

    private func tab(selected: Bool, action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button(action: action) {
            HStack(spacing: 7) { label() }
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(selected ? Theme.text : Theme.muted)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(selected ? Theme.elevated : .clear, in: .rect(cornerRadius: 8))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func shortName(_ kind: SessionKind) -> String {
        switch kind {
        case .ai(.claude): "Claude"
        case .ai(.codex): "Codex"
        case .ai(.gemini): "Gemini"
        case .shell: "Terminal"
        }
    }

    private func trailing(_ project: ProjectSummary) -> some View {
        HStack(spacing: 10) {
            if let git = model.git {
                HStack(spacing: 8) {
                    if !git.files.isEmpty { Text("\(git.files.count)M").foregroundStyle(Theme.warning) }
                    if git.pendingCommits > 0 { Text("↑\(git.pendingCommits)").foregroundStyle(Theme.success) }
                }
                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                .help("Arquivos alterados e commits a enviar")
            }
            if !model.showingPanel {
                Button("Salvar sessão") { model.showingSave = true }
                    .buttonStyle(HubButtonStyle(prominent: true))
                    .disabled(!project.isGitRepo)
            }
            Button { model.toggleSplit() } label: { Label("Dividir", systemImage: "rectangle.split.2x1") }
                .buttonStyle(HubButtonStyle(active: model.splitSession != nil))
                .disabled(model.store.sessions(of: project.url).count < 2)
            Button { model.showingPanel.toggle() } label: { Image(systemName: "sidebar.right") }
                .buttonStyle(HubButtonStyle(active: model.showingPanel))
                .help("Mostrar ou esconder o painel (⌥⌘I)")
        }
    }
}

/// "+ Nova sessão": o que já está aberto, o que dá para abrir e o que falta instalar.
struct NewSessionMenu: View {
    let model: AppModel
    let project: ProjectSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if model.installedProviders.isEmpty {
                HStack {
                    Text("Nenhuma IA conectada").foregroundStyle(Theme.muted)
                    Spacer()
                    Button("Provedores") { start { model.showingProviders = true } }
                }
            }
            ForEach(ProviderID.allCases.filter(model.isConnected), id: \.self) { id in
                row(.ai(id), title: id.displayName) {
                    if model.isRunning(.ai(id)) {
                        Button("Ir para") { go(.ai(id)) }
                    } else if case .installed = model.clis[id] {
                        Button("Continuar última") { start { model.open(id, in: project, resume: true) } }
                        Button("Abrir nova") { start { model.open(id, in: project, resume: false) } }
                    } else if case .missing(let hint) = model.clis[id] {
                        Button("Copiar instalação") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(hint.command, forType: .string)
                        }
                    } else {
                        Text("verificando…").foregroundStyle(Theme.muted)
                    }
                }
            }
            Hairline().padding(.vertical, 4)
            row(.shell, title: "Terminal") {
                if model.isRunning(.shell) {
                    Button("Ir para") { go(.shell) }
                } else {
                    Button("Abrir") { start { model.openShell(in: project) } }
                }
            }
        }
        .buttonStyle(HubButtonStyle())
        .padding(12)
        .frame(width: 430)
        .background(Theme.surface)
    }

    private func row(_ kind: SessionKind, title: String, @ViewBuilder actions: () -> some View) -> some View {
        HStack(spacing: 8) {
            Emblem(kind: kind, size: 20)
            Text(title).font(.system(size: 12.5, weight: .medium))
            Spacer()
            actions()
        }
        .padding(.vertical, 4)
    }

    private func go(_ kind: SessionKind) {
        start { model.select(kind) }
    }

    private func start(_ action: () -> Void) {
        model.showingNewSession = false
        action()
    }
}
