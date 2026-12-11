import AppKit
import Foundation
import StarHubCore
import SwiftUI

struct ProjectsHome: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                AppLogo(size: 44)
                Text("Projetos").font(.system(size: 22, weight: .semibold)).tracking(-0.4)
                Spacer()
                Button("Primeiros passos") { model.showingSetup = true }
                    .buttonStyle(HubButtonStyle())
                Button("Reescanear") { Task { await model.refresh() } }
                    .buttonStyle(HubButtonStyle())
                Button("Novo projeto") { model.showingNewProject = true }
                    .buttonStyle(HubButtonStyle(prominent: true))
            }
            if model.projects.isEmpty {
                Text("Nenhum projeto ainda. Crie o primeiro com ⌘N.").foregroundStyle(Theme.muted)
            }
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(model.projects) { project in
                        HStack(spacing: 6) {
                            Button { model.selectedProject = project.id } label: { card(project) }
                                .buttonStyle(.plain)
                            Menu {
                                Button("Mostrar no Finder") { NSWorkspace.shared.activateFileViewerSelecting([project.url]) }
                                Divider()
                                Button("Excluir projeto…", role: .destructive) { model.deleting = project }
                            } label: {
                                Image(systemName: "ellipsis")
                            }
                            .menuStyle(.borderlessButton)
                            .menuIndicator(.hidden)
                            .fixedSize()
                        }
                    }
                }
            }
        }
        .frame(maxWidth: 680, maxHeight: .infinity, alignment: .top)
        .padding(32)
        .frame(maxWidth: .infinity)
    }

    private func card(_ project: ProjectSummary) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(project.name).font(.system(size: 13.5, weight: .semibold))
                Text((project.url.path(percentEncoded: false) as NSString).abbreviatingWithTildeInPath).font(Theme.mono).foregroundStyle(Theme.subtle)
            }
            Spacer()
            if !project.hasHub { Text("Sem hub/").foregroundStyle(Theme.warning) }
            if !project.isGitRepo { Text("Sem git").foregroundStyle(Theme.warning) }
        }
        .padding(14)
        .background(Theme.surface, in: .rect(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).stroke(Theme.border) }
        .contentShape(.rect)
    }
}
