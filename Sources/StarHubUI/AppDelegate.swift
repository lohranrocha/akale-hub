import AppKit
import StarHubCore

@MainActor
package final class AppDelegate: NSObject, NSApplicationDelegate {
    package var model: AppModel?

    /// Fechar a janela não é sair: o app continua no Dock e as IAs continuam.
    package func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    package func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model else { return .terminateNow }
        let store = model.store
        // Desligamento e fim de sessão trazem o motivo no evento.
        let systemIsQuitting = NSAppleEventManager.shared().currentAppleEvent?
            .attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason)) != nil
        let plan = QuitPlan.decide(model.sessionState, systemIsQuitting: systemIsQuitting)
        guard case .cleanUp(let askUnsaved, let askRunning) = plan else { return .terminateNow }

        if askUnsaved, !confirm(
            "Sair sem salvar o contexto?", "O texto não salvo será perdido.", proceed: "Sair sem salvar") {
            return .terminateCancel
        }
        if askRunning > 0, !confirm(
            "Sair e encerrar \(askRunning == 1 ? "1 sessão" : "\(askRunning) sessões")?",
            "O trabalho em andamento para. As conversas podem ser retomadas depois.", proceed: "Sair e encerrar") {
            return .terminateCancel
        }
        Task {
            // Cada comando do git tem limite de tempo, então isto termina.
            while model.pendingWork > 0 { try? await Task.sleep(for: .milliseconds(200)) }
            await store.terminateAll()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    /// Cancelar é o botão padrão: um Enter distraído não perde nada.
    private func confirm(_ title: String, _ detail: String, proceed: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: "Cancelar")
        alert.addButton(withTitle: proceed)
        return alert.runModal() == .alertSecondButtonReturn
    }
}
