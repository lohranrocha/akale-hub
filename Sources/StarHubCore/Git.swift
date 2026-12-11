import Foundation

public struct GitError: Error, Equatable, Sendable {
    public let message: String
}

/// O git do sistema, sempre com lista de argumentos e sem pedir senha.
public struct Git: Sendable {
    private var environment: [String: String]

    public init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        var environment = environment
        // Variáveis herdadas que fariam o git agir em outro repositório.
        for key in ["GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE"] { environment[key] = nil }
        environment["GIT_TERMINAL_PROMPT"] = "0"
        // `git status` pega a trava do índice só para anotar um cache; olhar não pode atrapalhar quem grava.
        environment["GIT_OPTIONAL_LOCKS"] = "0"
        // Pelo mesmo motivo, o SSH falha em vez de esperar senha.
        if environment["GIT_SSH_COMMAND"] == nil { environment["GIT_SSH_COMMAND"] = "ssh -o BatchMode=yes" }
        self.environment = environment
    }

    /// O mesmo git com variáveis a mais, como um índice separado.
    func adding(_ extra: [String: String]) -> Git {
        // Direto no ambiente: o inicializador descarta variáveis herdadas como GIT_INDEX_FILE.
        var copy = self
        copy.environment.merge(extra) { _, new in new }
        return copy
    }

    public func run(_ arguments: [String], in directory: URL, timeout: Duration = .seconds(60)) async throws -> Command.Output {
        try await Command.run(
            // `core.fsmonitor` de um repositório mandaria o git rodar um programa só por olhar o estado.
            URL(filePath: "/usr/bin/git"), ["-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null"] + arguments, in: directory,
            environment: environment, timeout: timeout)
    }

    /// Roda e devolve a saída sem espaços nas pontas; falha vira `GitError`.
    @discardableResult
    public func check(_ arguments: [String], in directory: URL) async throws -> String {
        let output = try await run(arguments, in: directory)
        guard output.status == 0 else {
            let detail = output.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw GitError(message: "git \(arguments.first ?? "") falhou: \(detail)")
        }
        return output.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
