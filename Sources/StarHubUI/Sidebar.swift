import AppKit
import StarHubCore
import SwiftUI

struct Sidebar: View {
    let model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Projetos") {
                    model.showingProviders = false
                    model.selectedProject = nil
                }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.muted)
                Spacer()
                Button { model.showingNewProject = true } label: { Image(systemName: "plus") }
                    .buttonStyle(HubButtonStyle())
                    .help("Novo projeto (⌘N)")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            ScrollView {
                VStack(spacing: 2) {
                    ForEach(model.projects) { project in
                        projectRow(project)
                        ForEach(model.store.sessions(of: project.url)) { session in
                            sessionRow(project, session)
                        }
                    }
                }
                .padding(.horizontal, 8)
            }

            Hairline().padding(.horizontal, 12)
            CLIStatusView(model: model)
            Button { model.showingProviders = true } label: {
                Label("Provedores", systemImage: "person.crop.circle.badge.checkmark")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(model.showingProviders ? Theme.surface : .clear)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .background(Theme.chrome)
    }

    private func projectRow(_ project: ProjectSummary) -> some View {
        let selected = model.selectedProject == project.id
        return Button {
            model.showingProviders = false
            model.selectedProject = project.id
        } label: {
            HStack(spacing: 8) {
                Image(systemName: project.hasHub && project.isGitRepo ? "folder" : "exclamationmark.triangle")
                    .font(.system(size: 11))
                    .foregroundStyle(project.hasHub && project.isGitRepo ? Theme.muted : Theme.warning)
                    .frame(width: 14)
                Text(project.name).font(.system(size: 12.5, weight: selected ? .semibold : .regular)).lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(selected ? Theme.surface : .clear, in: .rect(cornerRadius: 7))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Mostrar no Finder") { NSWorkspace.shared.activateFileViewerSelecting([project.url]) }
            Divider()
            Button("Excluir projeto…", role: .destructive) { model.deleting = project }
        }
    }

    private func sessionRow(_ project: ProjectSummary, _ session: TerminalSession) -> some View {
        let selected = model.selectedProject == project.id && model.selectedKind == session.id.kind
        return Button {
            model.showingProviders = false
            model.selectedProject = project.id
            model.select(session.id.kind)
        } label: {
            HStack(spacing: 8) {
                Emblem(kind: session.id.kind, size: 14)
                Text(session.id.kind.displayName).lineLimit(1)
                Spacer()
                Text(session.isRunning ? "rodando" : "encerrada")
                    .font(Theme.small)
                    .foregroundStyle(session.isRunning ? Theme.success : Theme.warning)
            }
            .font(.system(size: 12))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(selected ? Theme.surface : .clear, in: .rect(cornerRadius: 7))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.leading, 18)
    }
}
