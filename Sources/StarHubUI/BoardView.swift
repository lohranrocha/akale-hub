import StarHubCore
import SwiftUI

/// O Quadro: `hub/backlog.md` em cinco colunas. Só leitura.
struct BoardView: View {
    let model: AppModel
    let project: ProjectSummary
    private var tasks: [BacklogTask] { model.tasks }
    @State private var section: String?
    @State private var owners: Set<ProviderID> = []
    @State private var opened: BacklogTask?
    @State private var secondOpinion = true

    private var sections: [String] {
        tasks.map(\.section).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    private var visible: [BacklogTask] {
        tasks.filter { task in
            (section == nil || task.section == section)
                && (owners.isEmpty || task.provider.map(owners.contains) == true)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if tasks.isEmpty {
                Text("O backlog ainda não tem tarefas. Edite hub/backlog.md.")
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(BacklogTask.Status.allCases, id: \.self) { column($0) }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .sheet(item: $opened) { detail($0) }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Quadro").font(.system(size: 14, weight: .semibold))
            Label("Somente leitura", systemImage: "lock").font(Theme.small).foregroundStyle(Theme.muted)
            Spacer()
            if sections.count > 1 {
                Picker("Seção", selection: $section) {
                    Text("Todas as seções").tag(String?.none)
                    ForEach(sections, id: \.self) { Text($0).tag(String?.some($0)) }
                }
                .labelsHidden()
                .fixedSize()
            }
            Button("Fechar fase…") { model.showingClosePhase = true }
                .buttonStyle(HubButtonStyle())
                .disabled(!project.isGitRepo || tasks.isEmpty)
            ForEach(ProviderID.allCases, id: \.self) { id in
                let active = owners.contains(id)
                Button {
                    if active { owners.remove(id) } else { owners.insert(id) }
                } label: {
                    HStack(spacing: 5) {
                        Circle().fill(Theme.color(of: id)).frame(width: 6, height: 6)
                        Text(id.rawValue.capitalized)
                    }
                }
                .buttonStyle(HubButtonStyle(active: active))
            }
        }
    }

    private func column(_ status: BacklogTask.Status) -> some View {
        let cards = visible.filter { $0.status == status }
        return VStack(spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(color(status)).frame(width: 6, height: 6)
                Text(status.rawValue).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Spacer()
                Text("\(cards.count)").font(Theme.small.monospacedDigit()).foregroundStyle(Theme.muted)
            }
            ScrollView {
                LazyVStack(spacing: 7) {
                    ForEach(cards) { task in
                        Button { opened = task } label: { card(task) }.buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.chrome, in: .rect(cornerRadius: 11))
        .overlay { RoundedRectangle(cornerRadius: 11).stroke(Theme.border) }
    }

    private func card(_ task: BacklogTask) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(task.id).font(Theme.mono).foregroundStyle(Theme.subtle)
            Text(MarkdownView.styled(task.title)).font(.system(size: 12, weight: .semibold)).lineLimit(4).multilineTextAlignment(.leading)
            chip(task)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Theme.surface, in: .rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).stroke(Theme.border) }
        .contentShape(.rect)
    }

    @ViewBuilder
    private func chip(_ task: BacklogTask) -> some View {
        if !task.owner.isEmpty {
            let color = task.provider.map { Theme.color(of: $0) } ?? Theme.muted
            Text(task.owner)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(color)
                .lineLimit(1)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(color.opacity(0.13), in: .capsule)
        }
    }

    private func color(_ status: BacklogTask.Status) -> Color {
        switch status {
        case .todo: Theme.muted
        case .doing: Theme.accent
        case .review: Theme.codex
        case .blocked: Theme.danger
        case .done: Theme.success
        }
    }

    private func detail(_ task: BacklogTask) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(task.id).font(Theme.mono).foregroundStyle(Theme.subtle)
                Text(task.status.rawValue).font(Theme.small).foregroundStyle(color(task.status))
                Spacer()
                chip(task)
            }
            Text(MarkdownView.styled(task.title)).font(.system(size: 17, weight: .semibold))
            field("Motivo", task.reason)
            field("Critério de aceite", task.acceptance)
            if task.status != .done {
                Hairline()
                if task.status == .review {
                    Picker("Ação", selection: $secondOpinion) {
                        Text("Segunda opinião").tag(true)
                        Text("Mandar fazer").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                if task.status == .review && secondOpinion {
                    ReviewForm(model: model, project: project, task: task) { opened = nil }
                } else {
                    AssignmentForm(model: model, project: project, task: task) { opened = nil }
                }
            }
            HStack {
                Spacer()
                Button("Fechar") { opened = nil }.keyboardShortcut(.cancelAction).buttonStyle(HubButtonStyle())
            }
        }
        .textSelection(.enabled)
        .padding(20)
        .frame(width: 560)
        .background(Theme.surface)
    }

    private func field(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Theme.muted)
            Text(MarkdownView.styled(value.isEmpty ? "Não informado" : value)).fixedSize(horizontal: false, vertical: true)
        }
    }
}
