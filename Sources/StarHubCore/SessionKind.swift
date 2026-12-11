import Foundation

/// O que roda numa aba: uma IA ou o terminal comum.
public enum SessionKind: Hashable, Sendable {
    case ai(ProviderID)
    case shell

    public var displayName: String {
        switch self {
        case .ai(let id): id.displayName
        case .shell: "Terminal"
        }
    }

    /// O shell do usuário na pasta do projeto, com o mesmo ambiente das CLIs.
    public static func shellLaunch(in project: URL, environment: [String: String]) -> TerminalLaunch {
        TerminalLaunch(
            executable: URL(filePath: environment["SHELL"] ?? "/bin/zsh"), arguments: ["-l"],
            environment: ShellEnvironment.forCLI(environment), directory: project)
    }
}
