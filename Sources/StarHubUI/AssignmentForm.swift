import StarHubCore
import SwiftUI

/// "Começar": qual IA, por quê, e o texto que ela vai receber.
struct AssignmentForm: View {
    let model: AppModel
    let project: ProjectSummary
    let task: BacklogTask
    var started: () -> Void
    @State private var provider: ProviderID?
    @State private var prompt = ""
    @State private var reason = ""

    private var running: Bool { provider.map { model.isRunning(.ai($0)) } ?? false }
    private var installed: Bool {
        return provider.map(model.installedProviders.contains) ?? false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Fazer com").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Theme.muted)
                Picker("IA", selection: $provider) {
                    Text("Escolha…").tag(ProviderID?.none)
                    ForEach(model.installedProviders, id: \.self) { Text($0.displayName).tag(ProviderID?.some($0)) }
                }
                .labelsHidden()
                .fixedSize()
                if let used = provider.flatMap({ try? model.usage[$0]?.get().fiveHour?.usedPercent }) {
                    Text("\(used)% das 5 horas usados").font(Theme.small).foregroundStyle(used >= 90 ? Theme.warning : Theme.muted)
                }
            }
            Text(reason).font(Theme.small).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            if let provider, let other = model.alternative(to: provider) {
                HStack(spacing: 8) {
                    Text("\(provider.displayName) está perto do limite.").font(Theme.small).foregroundStyle(Theme.warning)
                    Button("Usar \(other.displayName)") { self.provider = other }.buttonStyle(HubButtonStyle())
                }
            }
            MarkdownEditor(text: $prompt)
                .frame(height: 150)
                .clipShape(.rect(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).stroke(Theme.borderStrong) }
            HStack {
                Text(running ? "Já há uma sessão: o texto é colado nela, e você aperta Enter." : "Abre uma aba e envia este texto.")
                    .font(Theme.small)
                    .foregroundStyle(Theme.muted)
                Spacer()
                Button(running ? "Colar na sessão" : "Começar") {
                    guard let provider else { return }
                    model.start(prompt, with: provider, in: project)
                    started()
                }
                .buttonStyle(HubButtonStyle(prominent: true))
                .disabled(!installed || prompt.isEmpty)
            }
        }
        .task {
            let suggestion = model.suggestion(for: task)
            // A sugerida pode não estar conectada: aí a pessoa escolhe entre as que estão.
            provider = suggestion.provider.flatMap { model.installedProviders.contains($0) ? $0 : nil }
            reason = suggestion.reason
            prompt = Assignment.briefing(for: task)
        }
    }
}
