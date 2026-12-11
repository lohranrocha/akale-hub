import StarHubCore
import SwiftUI

struct ClosePhaseSheet: View {
    let model: AppModel
    let project: ProjectSummary
    @Environment(\.dismiss) private var dismiss
    @State private var plan: PhaseCloser.Plan?
    @State private var tag = ""
    @State private var acceptPending = false
    @State private var error: String?
    @State private var working = false
    @State private var closed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Fechar fase · \(project.name)").font(.system(size: 17, weight: .semibold))
            if closed {
                Label("Fase fechada: a versão \(tag) está no GitHub.", systemImage: "checkmark.circle")
                    .foregroundStyle(Theme.success)
            } else if let plan {
                pending(plan)
                TextField("Nome da versão", text: $tag)
                Text("Registra no diário de decisões, envia e marca esta versão no GitHub. Salve a sessão antes.")
                    .font(Theme.small)
                    .foregroundStyle(Theme.muted)
            }
            if let error { Text(error).foregroundStyle(Theme.warning).textSelection(.enabled) }
            HStack {
                Spacer()
                Button(closed ? "Fechar" : "Cancelar") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(HubButtonStyle())
                    .disabled(working)
                if !closed {
                    Button(working ? "Fechando…" : "Fechar fase", action: close)
                        .buttonStyle(HubButtonStyle(prominent: true))
                        .disabled(plan == nil || working || tag.isEmpty || (plan?.isComplete == false && !acceptPending))
                }
            }
        }
        .padding(20)
        .frame(width: 520)
        .background(Theme.surface)
        .interactiveDismissDisabled(working)
        .task {
            do {
                let loaded = try await model.closer.plan(project.url)
                tag = loaded.suggestedTag
                plan = loaded
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    @ViewBuilder
    private func pending(_ plan: PhaseCloser.Plan) -> some View {
        if plan.isComplete {
            Label("Nenhuma tarefa ou critério em aberto.", systemImage: "checkmark.circle").foregroundStyle(Theme.success)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(plan.openTasks, id: \.self) { Text("Tarefa: \($0)") }
                    ForEach(plan.openCriteria, id: \.self) { Text("Critério: \($0)") }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 150)
            Toggle("Fechar mesmo com isso em aberto.", isOn: $acceptPending)
        }
    }

    private func close() {
        guard let plan else { return }
        working = true
        error = nil
        Task {
            do {
                try await model.closePhase(plan, tag: tag, in: project)
                closed = true
            } catch {
                self.error = (error as? GitError)?.message ?? error.localizedDescription
            }
            working = false
        }
    }
}
