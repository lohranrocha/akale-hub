import StarHubCore
import SwiftUI

/// Escolher quem entrevista e abrir a conversa.
struct PlanSheet: View {
    let model: AppModel
    let project: ProjectSummary
    @Environment(\.dismiss) private var dismiss
    @State private var provider = ProviderID.claude

    private var installed: Bool {
        model.installedProviders.contains(provider)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Montar o plano de \(project.name)").font(.system(size: 17, weight: .semibold))
            Text("A IA abre numa aba e faz algumas perguntas, uma por vez. Com as respostas, ela preenche o contexto, o Quadro e o diário de decisões. Você acompanha tudo.")
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            Picker("Gerente", selection: $provider) {
                ForEach(model.installedProviders, id: \.self) { Text($0.displayName).tag($0) }
            }
            .fixedSize()
            if let used = try? model.usage[provider]?.get().fiveHour?.usedPercent {
                Text("\(used)% das 5 horas usados").font(Theme.small).foregroundStyle(Theme.muted)
            }
            HStack {
                Spacer()
                Button("Cancelar") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(HubButtonStyle())
                Button("Começar a entrevista") {
                    model.start(Assignment.planningPrompt, with: provider, in: project)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(HubButtonStyle(prominent: true))
                .disabled(!installed)
            }
        }
        .padding(20)
        .frame(width: 480)
        .background(Theme.surface)
        .task { if !installed, let first = model.installedProviders.first { provider = first } }
    }
}
