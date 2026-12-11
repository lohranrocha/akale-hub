import StarHubCore
import SwiftUI

enum PanelSection: String, CaseIterable {
    case context = "Contexto", backlog = "Backlog", decisions = "Decisões"
}

/// Memória compartilhada do projeto e o git, sempre à mão.
struct RightPanel: View {
    let model: AppModel
    let project: ProjectSummary

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            Picker("Painel", selection: $model.panelSection) {
                ForEach(PanelSection.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(10)
            Hairline()
            switch model.panelSection {
            case .context: ContextEditorView(model: model, project: project)
            case .backlog: readOnly(model.backlogText, "hub/backlog.md")
            case .decisions: readOnly(model.decisionsText, "hub/decisoes.md")
            }
            Hairline()
            footer
        }
        .background(Theme.chrome)
    }

    private func readOnly(_ text: String?, _ path: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(path) · somente leitura")
                .font(Theme.mono)
                .foregroundStyle(Theme.muted)
                .padding(10)
            MarkdownView(text: text ?? "Arquivo não encontrado.")
                .id(path)
        }
        .frame(maxHeight: .infinity)
    }

    private var footer: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.triangle.branch").foregroundStyle(Theme.muted)
                Text(model.git?.branch ?? "sem git").font(.custom("Menlo", size: 12)).lineLimit(1)
                Spacer()
                if let git = model.git {
                    Text("Alterados").foregroundStyle(Theme.muted)
                    Text("\(git.files.count)")
                        .font(Theme.small.weight(.bold).monospacedDigit())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .foregroundStyle(git.files.isEmpty ? Theme.text : Theme.onAccent)
                        .background(git.files.isEmpty ? Theme.elevated : Theme.badge, in: .capsule)
                    if git.pendingCommits > 0 { Text("↑\(git.pendingCommits)").foregroundStyle(Theme.success) }
                }
            }
            Button { model.showingSave = true } label: {
                Label("Salvar sessão", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity).padding(.vertical, 3)
            }
            .buttonStyle(HubButtonStyle(prominent: true))
            .disabled(!project.isGitRepo)
        }
        .padding(12)
    }
}
