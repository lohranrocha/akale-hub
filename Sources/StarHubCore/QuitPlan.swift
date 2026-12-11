/// O que o app tem aberto na hora de sair.
public struct SessionState: Sendable {
    public let running: Int
    /// Inclui as encerradas, que ainda podem ter deixado processo.
    public let sessions: Int
    public let unsavedText: Bool
    public let pendingWork: Bool

    public init(running: Int, sessions: Int, unsavedText: Bool, pendingWork: Bool) {
        self.running = running
        self.sessions = sessions
        self.unsavedText = unsavedText
        self.pendingWork = pendingWork
    }
}

public enum QuitPlan: Equatable, Sendable {
    case now
    /// Perguntar o que for preciso, esperar envios, encerrar os processos e sair.
    case cleanUp(askUnsaved: Bool, askRunning: Int)

    /// No desligamento do Mac não se pergunta nada, para não travar.
    public static func decide(_ state: SessionState, systemIsQuitting: Bool) -> QuitPlan {
        guard state.sessions > 0 || state.unsavedText || state.pendingWork else { return .now }
        return .cleanUp(
            askUnsaved: !systemIsQuitting && state.unsavedText,
            askRunning: systemIsQuitting ? 0 : state.running)
    }
}
