import Foundation
import Observation
import StarHubCore

struct SessionLimitReached: LocalizedError {
    let limit: Int
    var errorDescription: String? { "Já há \(limit) sessões rodando. Encerre uma antes de abrir outra." }
}

/// As sessões pertencem ao app: trocar de projeto ou fechar a janela não as mata.
@MainActor @Observable
final class SessionStore {
    private(set) var sessions: [TerminalSession] = []
    /// Enquanto há IA rodando, pede ao macOS para não pausar o app.
    @ObservationIgnored private var activity: (any NSObjectProtocol)?

    var running: [TerminalSession] { sessions.filter(\.isRunning) }

    func session(_ id: TerminalSession.ID) -> TerminalSession? {
        sessions.first { $0.id == id }
    }

    func sessions(of project: URL) -> [TerminalSession] {
        sessions.filter { $0.id.project == project }
    }

    /// Uma sessão por projeto e tipo; uma encerrada é substituída no mesmo lugar.
    func open(
        _ id: TerminalSession.ID, projectName: String, config: HubConfig, readOnly: Bool = false,
        launch: () throws -> TerminalLaunch
    ) throws {
        let existing = sessions.firstIndex { $0.id == id }
        if let existing, sessions[existing].isRunning { return }
        guard running.count < config.terminal.maxSessions else {
            throw SessionLimitReached(limit: config.terminal.maxSessions)
        }
        let session = TerminalSession(
            id: id, projectName: projectName, launch: try launch(),
            scrollbackLines: config.terminal.scrollbackLines, isReadOnly: readOnly)
        session.onExit = { [weak self] in self?.updateActivity() }
        if let existing {
            sessions[existing] = session
        } else {
            sessions.append(session)
        }
        updateActivity()
    }

    func close(_ id: TerminalSession.ID) async {
        guard let session = session(id) else { return }
        await session.terminate()
        sessions.removeAll { $0 === session }
        updateActivity()
    }

    /// Em paralelo: sair não pode levar três segundos por sessão.
    func terminateAll() async {
        await withTaskGroup(of: Void.self) { group in
            for session in sessions {
                group.addTask { await session.terminate() }
            }
        }
    }

    private func updateActivity() {
        if running.isEmpty, let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
        } else if !running.isEmpty, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep, reason: "IAs trabalhando no Akale Hub")
        }
    }
}
