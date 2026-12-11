import StarHubCore
import SwiftUI

struct DeleteProjectSheet: View {
    let model: AppModel
    let project: ProjectSummary
    @Environment(\.dismiss) private var dismiss
    @State private var risks: [String]?
    @State private var working = false

    private var running: Int { model.store.sessions(of: project.url).filter(\.isRunning).count }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Excluir “\(project.name)”?").font(.system(size: 17, weight: .semibold))
            Text("A pasta vai para a Lixeira do Mac, de onde dá para recuperar. O repositório no GitHub, se houver, não é apagado.")
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            Text((project.url.path(percentEncoded: false) as NSString).abbreviatingWithTildeInPath)
                .font(Theme.mono)
                .textSelection(.enabled)
            if running > 0 {
                Label(running == 1 ? "1 sessão aberta será encerrada." : "\(running) sessões abertas serão encerradas.",
                      systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Theme.warning)
            }
            ForEach(risks ?? [], id: \.self) { risk in
                Label(risk, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warning)
            }
            HStack {
                Spacer()
                // Cancelar é o padrão: um Enter distraído não exclui nada.
                Button("Cancelar") { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(HubButtonStyle())
                    .disabled(working)
                Button("Mover para a Lixeira") {
                    working = true
                    Task {
                        await model.deleteProject(project)
                        dismiss()
                    }
                }
                .buttonStyle(HubButtonStyle(tint: Theme.danger))
                .disabled(risks == nil || working)
            }
        }
        .padding(20)
        .frame(width: 480)
        .background(Theme.surface)
        .interactiveDismissDisabled(working)
        .task { risks = await model.atRisk(project) }
    }
}
