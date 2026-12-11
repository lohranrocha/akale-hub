import AppKit
import Observation
import StarHubCore
import SwiftTerm

/// Uma CLI rodando num projeto. A sessão é dona do terminal, não a tela.
@MainActor @Observable
final class TerminalSession: Identifiable {
    struct ID: Hashable {
        let project: URL
        let kind: SessionKind
    }

    let id: ID
    let projectName: String
    /// Aberta para revisar: a CLI não pode alterar arquivos.
    let isReadOnly: Bool
    private(set) var isRunning = true
    private(set) var failure: String?
    @ObservationIgnored let view: LocalProcessTerminalView
    @ObservationIgnored private var listener: Listener?
    @ObservationIgnored private var pid: pid_t = 0
    @ObservationIgnored var onExit: () -> Void = {}

    init(id: ID, projectName: String, launch: TerminalLaunch, scrollbackLines: Int, isReadOnly: Bool = false) {
        self.isReadOnly = isReadOnly
        self.id = id
        self.projectName = projectName
        view = LocalProcessTerminalView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        view.font = NSFont(name: "Menlo", size: 12.5) ?? .monospacedSystemFont(ofSize: 12.5, weight: .regular)
        view.nativeBackgroundColor = NSColor(Theme.background)
        view.nativeForegroundColor = NSColor(Theme.text)
        view.changeScrollback(scrollbackLines)

        let listener = Listener(session: self)
        self.listener = listener
        view.processDelegate = listener
        let command = launch.guarded
        view.startProcess(
            executable: command.executable,
            args: command.arguments,
            environment: launch.environment.map { "\($0.key)=\($0.value)" },
            currentDirectory: launch.directory.path(percentEncoded: false))
        pid = view.process.shellPid
    }

    /// Encerramento nosso, não o `terminate()` do SwiftTerm: leva os filhos junto.
    func terminate() async {
        // O PID fica guardado: depois que a CLI sai, ainda pode haver filho dela rodando.
        await ProcessTree.terminate(pid)
    }

    private func askedForAttention(_ message: String) {
        Notifier.attention(
            from: "\(id.project.path)-\(id.kind.displayName)",
            title: "\(id.kind.displayName) · \(projectName)", body: message)
    }

    private func finished(failure: String?) {
        guard isRunning else { return }
        isRunning = false
        self.failure = failure
        onExit()
    }

    @MainActor
    private final class Listener: LocalProcessTerminalViewDelegate {
        weak var session: TerminalSession?

        init(session: TerminalSession) { self.session = session }

        func processTerminated(source: TerminalView, exitCode: Int32?) { session?.finished(failure: nil) }

        func processFailedToStart(source: TerminalView, error: LocalProcessError) {
            session?.finished(failure: "Não foi possível abrir a CLI: \(error)")
        }

        func bellRang(source: LocalProcessTerminalView, style: BellStyle) {
            session?.askedForAttention("Pediu a sua atenção.")
        }

        func notificationPosted(source: LocalProcessTerminalView, title: String, body: String) {
            session?.askedForAttention(body.isEmpty ? title : body)
        }

        func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
        func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    }
}
