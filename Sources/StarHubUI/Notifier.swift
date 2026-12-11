import AppKit
import UserNotifications

/// Avisa pelo macOS quando uma CLI chama atenção e o app está fora de foco.
@MainActor
enum Notifier {
    private static var last: [String: Date] = [:]

    static func attention(from session: String, title: String, body: String) {
        // Fora do .app (nos testes) a central de notificações não existe.
        guard Bundle.main.bundleIdentifier == "dev.akalehub.app", !NSApp.isActive else { return }
        // Uma CLI pode tocar o sino várias vezes seguidas.
        if let previous = last[session], Date.now.timeIntervalSince(previous) < 10 { return }
        last[session] = .now
        NSApp.requestUserAttention(.informationalRequest)
        Task {
            let center = UNUserNotificationCenter.current()
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            try? await center.add(UNNotificationRequest(identifier: session, content: content, trigger: nil))
        }
    }
}
