import StarHubCore
import SwiftUI

/// "Pedir segunda opinião": outra IA, em modo de leitura.
struct ReviewForm: View {
    let model: AppModel
    let project: ProjectSummary
    let task: BacklogTask
    var started: () -> Void
    @State private var author: ProviderID?
    @State private var reviewer: ProviderID?
    @State private var prompt = ""

    private var running: Bool { reviewer.map { model.isRunning(.ai($0)) } ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 14) {
                picker("Quem fez", selection: $author, options: ProviderID.allCases, none: "Eu")
                picker("Quem revisa", selection: $reviewer, options: model.installedProviders.filter { $0 != author }, none: "Escolha…")
                if let used = reviewer.flatMap({ try? model.usage[$0]?.get().fiveHour?.usedPercent }) {
                    Text("\(used)% das 5 horas usados").font(Theme.small).foregroundStyle(used >= 90 ? Theme.warning : Theme.muted)
                }
            }
            MarkdownEditor(text: $prompt)
                .frame(height: 150)
                .clipShape(.rect(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).stroke(Theme.borderStrong) }
            HStack {
                Text(running ? "Encerre a sessão dessa IA antes: a revisão abre em modo de leitura." : "Abre em modo de leitura: ela não altera arquivos.")
                    .font(Theme.small)
                    .foregroundStyle(running ? Theme.warning : Theme.muted)
                Spacer()
                Button("Pedir segunda opinião") {
                    guard let reviewer else { return }
                    model.review(prompt, with: reviewer, in: project)
                    started()
                }
                .buttonStyle(HubButtonStyle(prominent: true))
                .disabled(reviewer == nil || running || prompt.isEmpty)
            }
        }
        .task {
            author = task.provider
            reviewer = model.suggestedReviewer(author: task.provider)
            prompt = Assignment.review(of: task, author: task.provider)
        }
        .onChange(of: author) { _, new in
            if reviewer == new { reviewer = model.suggestedReviewer(author: new) }
            prompt = Assignment.review(of: task, author: new)
        }
    }

    private func picker(_ title: String, selection: Binding<ProviderID?>, options: [ProviderID], none: String) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Theme.muted)
            Picker(title, selection: selection) {
                Text(none).tag(ProviderID?.none)
                ForEach(options, id: \.self) { Text($0.rawValue.capitalized).tag(ProviderID?.some($0)) }
            }
            .labelsHidden()
            .fixedSize()
        }
    }
}
