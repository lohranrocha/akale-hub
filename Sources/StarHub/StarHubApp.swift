import AppKit
import StarHubUI
import SwiftUI

@main
struct StarHubApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model = AppModel()

    var body: some Scene {
        // Janela única (docs/arquitetura.md, seção 4).
        Window("Akale Hub", id: "principal") {
            ContentView(model: model)
                .onAppear { delegate.model = model }
                .preferredColorScheme(.dark)
                .frame(minWidth: 960, minHeight: 600)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1440, height: 900)
        .commands {
            CommandGroup(replacing: .newItem) { NewProjectCommand(model: model) }
            CommandMenu("Sessão") {
                Button("Nova sessão…") { model.showingNewSession = true }
                    .keyboardShortcut("t")
                    .disabled(model.project == nil)
                Button("Dividir tela") { model.toggleSplit() }
                    .keyboardShortcut("d")
                    .disabled(model.project == nil)
                Button("Salvar sessão…") { model.showingSave = true }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
                    .disabled(model.project?.isGitRepo != true)
                Button("Limpar terminal") { model.clearFocusedTerminal() }
                    .keyboardShortcut("k")
                Divider()
                ForEach(1...9, id: \.self) { number in
                    Button(number == 1 ? "Quadro" : "Aba \(number)") { model.selectTab(number - 1) }
                        .keyboardShortcut(KeyEquivalent(Character("\(number)")))
                        .disabled(model.project == nil)
                }
            }
            CommandGroup(replacing: .help) {
                Button("Primeiros passos") { model.showingSetup = true }
                Button("Provedores") { model.showingProviders = true }
            }
            CommandGroup(after: .sidebar) {
                Button("Mostrar ou esconder o painel") { model.showingPanel.toggle() }
                    .keyboardShortcut("i", modifiers: [.command, .option])
            }
        }

        Settings {
            SettingsView(model: model)
                .preferredColorScheme(.dark)
        }
    }
}

/// ⌘N também funciona com a janela fechada.
private struct NewProjectCommand: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Novo projeto…") {
            openWindow(id: "principal")
            model.showingNewProject = true
        }
        .keyboardShortcut("n")
    }
}
