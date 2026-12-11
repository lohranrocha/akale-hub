import AppKit
import StarHubCore
import SwiftUI

/// A janela: barra superior, projetos, centro e painel (projetos, centro e painel).
package struct ContentView: View {
    let model: AppModel

    package init(model: AppModel) { self.model = model }

    @AppStorage("larguraDoPainel") private var panelWidth = 332.0

    package var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            TopBar(model: model)
            Hairline()
            HStack(spacing: 0) {
                Sidebar(model: model).frame(width: 232)
                Hairline(vertical: true)
                center.frame(maxWidth: .infinity, maxHeight: .infinity)
                if let project = model.project, model.showingPanel, !model.showingProviders {
                    ResizeHandle(width: $panelWidth)
                    RightPanel(model: model, project: project).frame(width: panelWidth)
                }
            }
        }
        .background(Theme.background)
        .foregroundStyle(Theme.text)
        .font(Theme.ui)
        .tint(Theme.accent)
        .ignoresSafeArea(.container, edges: .top)
        .sheet(isPresented: Binding(get: { model.login != nil }, set: { if !$0 { Task { await model.finishLogin() } } })) {
            if let login = model.login { LoginSheet(model: model, id: login.id, session: login.session) }
        }
        .sheet(item: $model.deleting) { DeleteProjectSheet(model: model, project: $0) }
        .sheet(isPresented: $model.showingNewProject) { NewProjectSheet(model: model) }
        .sheet(isPresented: $model.showingSetup) { SetupSheet(model: model) }
        .sheet(isPresented: $model.showingClosePhase) {
            if let project = model.project { ClosePhaseSheet(model: model, project: project) }
        }
        .sheet(isPresented: $model.showingPlan) {
            if let project = model.project { PlanSheet(model: model, project: project) }
        }
        .alert(
            "Arquivos gerados foram editados à mão",
            isPresented: Binding(get: { !model.editedGenerated.isEmpty }, set: { if !$0 { model.editedGenerated = [] } })
        ) {
            Button("Cancelar", role: .cancel) {}
            Button("Sobrescrever", role: .destructive) { model.updateGenerated(overwriteEdited: true) }
        } message: {
            Text("\(model.editedGenerated.map(\.name).joined(separator: " e ")) mudou fora do Akale Hub. Sobrescrever apaga essas mudanças.")
        }
        .sheet(isPresented: $model.showingSave) {
            if let project = model.project { SaveSessionSheet(model: model, project: project) }
        }
        .confirmationDialog(
            "Encerrar \(model.closing?.kind.displayName ?? "")?",
            isPresented: Binding(get: { model.closing != nil }, set: { if !$0 { model.closing = nil } }),
            presenting: model.closing
        ) { id in
            Button("Encerrar", role: .destructive) { Task { await model.close(id) } }
        } message: { _ in
            Text("O que estiver rodando nela para agora. A conversa de uma IA pode ser retomada com \"Continuar última\".")
        }
        .alert(
            "Não foi possível abrir",
            isPresented: Binding(get: { model.sessionError != nil }, set: { if !$0 { model.sessionError = nil } })
        ) {} message: {
            Text(model.sessionError ?? "")
        }
        .task { await model.watch() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await model.refresh() }
        }
    }

    private var center: some View {
        VStack(spacing: 0) {
            ForEach(model.warnings, id: \.self) { warning in
                banner(warning)
            }
            if let warning = model.billingWarning { banner(warning) }
            if model.showingProviders {
                ProvidersView(model: model)
            } else if let project = model.project {
                if !project.hasHub { banner("Este projeto não tem a pasta hub/ completa.") }
                if !project.isGitRepo { banner("Este projeto não é um repositório git.") }
                if model.contextOutOfDate { outOfDateBanner }
                if model.needsPlan { planBanner }
                if let kind = model.selectedKind, let session = model.store.session(.init(project: project.url, kind: kind)) {
                    HStack(spacing: 0) {
                        TerminalPane(model: model, project: project, session: session, focused: true)
                        if let other = model.splitSession {
                            Hairline(vertical: true)
                            TerminalPane(model: model, project: project, session: other, focused: false)
                        }
                    }
                } else {
                    BoardView(model: model, project: project).id(project.url)
                }
            } else {
                ProjectsHome(model: model)
            }
        }
    }

    private var planBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles").foregroundStyle(Theme.accent)
            Text("Este projeto ainda não tem plano. O gerente faz algumas perguntas e monta o contexto e as tarefas.")
            Spacer()
            Button("Montar o plano com o gerente") { model.showingPlan = true }
                .buttonStyle(HubButtonStyle(prominent: true))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Theme.accentSoft)
    }

    private var outOfDateBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(Theme.warning)
            Text("O contexto mudou, e CLAUDE.md e AGENTS.md ainda não acompanharam.")
            Spacer()
            Button("Atualizar") { model.updateGenerated() }.buttonStyle(HubButtonStyle())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Theme.warning.opacity(0.08))
    }

    /// Avisos fixos: ficam até a causa ser resolvida.
    private func banner(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .foregroundStyle(Theme.warning)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Theme.warning.opacity(0.08))
    }
}
