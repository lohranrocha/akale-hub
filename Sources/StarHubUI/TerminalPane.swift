import StarHubCore
import SwiftUI

/// Um terminal com o cabeçalho fino.
struct TerminalPane: View {
    let model: AppModel
    let project: ProjectSummary
    let session: TerminalSession
    let focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Circle().fill(Theme.color(of: session.id.kind)).frame(width: 7, height: 7)
                Text(session.id.kind.displayName).font(.system(size: 12, weight: .semibold))
                Text(session.isRunning ? "Rodando" : "Encerrada")
                    .font(Theme.small)
                    .foregroundStyle(session.isRunning ? Theme.success : Theme.warning)
                if case .ai(let id) = session.id.kind, !model.billingKeys(for: id).isEmpty {
                    Label("Chave de API: pode cobrar por uso", systemImage: "exclamationmark.triangle.fill")
                        .font(Theme.small)
                        .foregroundStyle(Theme.warning)
                }
                if let failure = session.failure { Text(failure).foregroundStyle(Theme.warning).lineLimit(1) }
                Spacer()
                if session.isRunning {
                    Button("Encerrar") { model.closing = session.id }
                        .buttonStyle(HubButtonStyle(tint: Theme.danger))
                } else if case .ai(let id) = session.id.kind {
                    Button("Continuar última conversa") { model.open(id, in: project, resume: true) }
                        .buttonStyle(HubButtonStyle())
                } else {
                    Button("Abrir de novo") { model.openShell(in: project) }
                        .buttonStyle(HubButtonStyle())
                }
            }
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(height: 36)
            Hairline()
            TerminalContainer(terminal: session.view, focused: focused)
        }
        .background(Theme.background)
    }
}
