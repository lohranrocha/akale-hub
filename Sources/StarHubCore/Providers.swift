import Foundation

public struct InstallHint: Equatable, Sendable {
    public let command: String
    public let docsURL: URL
    public let note: String
}

/// A conta em que a CLI está, pelo que ela mesma informa.
public struct Account: Equatable, Sendable {
    /// `nil` quando a CLI não tem como dizer (caso do `agy`).
    public var loggedIn: Bool?
    public var email: String?
    public var plan: String?

    public init(loggedIn: Bool? = nil, email: String? = nil, plan: String? = nil) {
        self.loggedIn = loggedIn
        self.email = email
        self.plan = plan
    }

    /// "ana@exemplo.com" vira "a•••@exemplo.com".
    public static func masked(_ email: String) -> String {
        guard let at = email.firstIndex(of: "@"), let first = email.first, first != "@" else { return "•••" }
        return "\(first)•••\(email[at...])"
    }
}

public struct Installation: Equatable, Sendable {
    public let version: String
    public let pinnedVersion: String
    public let executable: URL
    /// Login ausente ou que não usa a assinatura.
    public let loginWarning: String?
    public let account: Account

    public init(
        version: String, pinnedVersion: String, executable: URL, loginWarning: String?, account: Account = Account()
    ) {
        self.account = account
        self.version = version
        self.pinnedVersion = pinnedVersion
        self.executable = executable
        self.loginWarning = loginWarning
    }

    public var matchesPin: Bool { version == pinnedVersion }

    /// Só versão mais antiga que a testada pede atenção: mais nova é o normal para quem acabou de instalar.
    public var isOutdated: Bool { version.compare(pinnedVersion, options: .numeric) == .orderedAscending }
}

public enum DetectResult: Equatable, Sendable {
    case installed(Installation)
    case missing(InstallHint)
    /// O executável existe, mas `--version` falhou.
    case failed(String, InstallHint)
}

/// O que o terminal embutido precisa para abrir uma CLI.
public struct TerminalLaunch: Equatable, Sendable {
    public let executable: URL
    public let arguments: [String]
    public let environment: [String: String]
    public let directory: URL

    public init(executable: URL, arguments: [String], environment: [String: String], directory: URL) {
        self.executable = executable
        self.arguments = arguments
        self.environment = environment
        self.directory = directory
    }

    /// Entrada na pasta e só então a CLI. O SwiftTerm ignora uma pasta que não abre.
    /// Caminho e argumentos vão como parâmetros do shell, nunca dentro do texto do comando.
    public var guarded: (executable: String, arguments: [String]) {
        ("/bin/sh", [
            "-c", #"cd -- "$1" || { echo "Akale Hub: a pasta do projeto não abriu."; exit 1; }; shift; exec "$@""#, "sh",
            directory.path(percentEncoded: false), executable.path(percentEncoded: false),
        ] + arguments)
    }
}

public protocol Provider: Sendable {
    var id: ProviderID { get }
    func detect() async -> DetectResult
    /// `prompt` é a primeira mensagem, enviada assim que a CLI abre.
    /// `readOnly` usa o modo de leitura da própria CLI, para revisar sem alterar.
    func launch(in project: URL, resume: Bool, prompt: String?, readOnly: Bool) throws -> TerminalLaunch
}

public struct ProviderMissing: Error, Equatable, LocalizedError {
    public let id: ProviderID
    public var errorDescription: String? { "\(id.displayName) não está instalado." }
}

public struct CLIProvider: Provider {
    public let id: ProviderID
    private let settings: HubConfig.Provider
    private let environment: [String: String]

    /// `environment` é o do shell do usuário.
    public init(id: ProviderID, config: HubConfig, environment: [String: String]) {
        self.id = id
        self.settings = config[id]
        self.environment = ShellEnvironment.forCLI(environment)
    }

    public var installHint: InstallHint {
        let version = settings.pinnedVersion
        return switch id {
        case .claude:
            InstallHint(
                command: "curl -fsSL https://claude.ai/install.sh | bash -s \(version)",
                docsURL: URL(string: "https://code.claude.com/docs/en/setup")!,
                note: "Depois rode `claude` uma vez para entrar com a assinatura.")
        case .codex:
            InstallHint(
                command: "npm install -g @openai/codex@\(version)",
                docsURL: URL(string: "https://developers.openai.com/codex")!,
                note: "Depois rode `codex login` e entre com o ChatGPT.")
        case .gemini:
            InstallHint(
                command: "curl -fsSL https://antigravity.google/cli/install.sh | bash",
                docsURL: URL(string: "https://antigravity.google/docs")!,
                note: "Depois rode `agy` uma vez para entrar com a conta Google.")
        }
    }

    var executable: URL? {
        let candidates: [String]
        if let command = settings.command, !command.isEmpty {
            candidates = [(command as NSString).expandingTildeInPath]
        } else {
            candidates = (environment["PATH"] ?? "").split(separator: ":")
                .map { ($0 as NSString).appendingPathComponent(id.executableName) }
        }
        return candidates
            .first { $0.hasPrefix("/") && FileManager.default.isExecutableFile(atPath: $0) }
            .map { URL(filePath: $0) }
    }

    public func detect() async -> DetectResult {
        await detect(checkingLogin: true)
    }

    /// Sem `checkingLogin`, só vê se está instalada e em que versão: nada sobre a conta.
    public func detect(checkingLogin: Bool) async -> DetectResult {
        guard let executable else { return .missing(installHint) }
        guard let output = await ask(executable, ["--version"]), output.status == 0,
              let version = output.stdout.firstMatch(of: /\d+\.\d+\.\d+/)
        else { return .failed("\(id.executableName) --version não respondeu.", installHint) }
        let (warning, account) = checkingLogin ? await login(executable) : (nil, Account())
        return .installed(Installation(
            version: String(version.output), pinnedVersion: settings.pinnedVersion,
            executable: executable, loginWarning: warning, account: account))
    }

    /// Os argumentos que abrem o login da própria CLI. O `agy` pede o login ao abrir.
    public var loginArguments: [String] {
        switch id {
        case .claude: ["auth", "login"]
        case .codex: ["login"]
        case .gemini: []
        }
    }

    /// O login roda na pasta pessoal, fora de qualquer projeto.
    public func loginLaunch(in home: URL) throws -> TerminalLaunch {
        guard let executable else { throw ProviderMissing(id: id) }
        return TerminalLaunch(executable: executable, arguments: loginArguments, environment: environment, directory: home)
    }

    private func ask(_ executable: URL, _ arguments: [String]) async -> Command.Output? {
        try? await Command.run(executable, arguments, environment: environment, timeout: .seconds(10))
    }

    /// O `agy` não tem comando que informe o login.
    private func login(_ executable: URL) async -> (warning: String?, account: Account) {
        switch id {
        case .claude:
            guard let output = await ask(executable, ["auth", "status"]),
                  let status = try? JSONSerialization.jsonObject(with: Data(output.stdout.utf8)) as? [String: Any]
            else { return (nil, Account()) }
            let loggedIn = status["loggedIn"] as? Bool
            let account = Account(
                loggedIn: loggedIn, email: status["email"] as? String,
                plan: (status["subscriptionType"] as? String)?.capitalized)
            if loggedIn == false { return ("Sem login: entre com a sua assinatura.", account) }
            let method = status["authMethod"] as? String
            let warning = method == nil || method == "claude.ai" ? nil : "O login não é o da assinatura e pode cobrar por uso."
            return (warning, account)
        case .codex:
            guard let output = await ask(executable, ["login", "status"]) else { return (nil, Account()) }
            let text = (output.stdout + output.stderr).lowercased()
            if text.contains("not logged in") { return ("Sem login: entre com o ChatGPT.", Account(loggedIn: false)) }
            guard text.contains("logged in") else { return (nil, Account()) }
            let warning = text.contains("api key") ? "O login usa chave de API e pode cobrar por uso." : nil
            var account = await UsageReader.codexAccount(executable, environment: environment)
            account.loggedIn = true
            return (warning, account)
        case .gemini:
            return (nil, Account())
        }
    }

    public func launch(in project: URL, resume: Bool, prompt: String? = nil, readOnly: Bool = false) throws -> TerminalLaunch {
        guard let executable else { throw ProviderMissing(id: id) }
        let arguments: [String] = switch id {
        case .claude: resume ? ["--continue"] : []
        // Sem o servidor compartilhado, que sobreviveria ao app e se atualiza sozinho.
        // Sem a pergunta de atualização, que vem com "atualizar agora" selecionado.
        case .codex: (resume ? ["resume", "--last"] : []) + ["--no-daemon", "-c", "check_for_update_on_startup=false"]
        // O config.json já recusa modelo que não seja Gemini.
        case .gemini: ["--model", settings.model ?? "gemini-4-neon-high"] + (resume ? ["--continue"] : [])
        }
        let readOnlyFlags: [String] = switch id {
        case .claude: ["--permission-mode", "plan"]
        case .codex: ["--sandbox", "read-only"]
        case .gemini: ["--mode", "plan"]
        }
        let guardrail = readOnly ? readOnlyFlags : []
        // O texto vai como um argumento único, nunca dentro de um comando.
        let first: [String] = prompt.map { id == .gemini ? ["--prompt-interactive", $0] : [$0] } ?? []
        return TerminalLaunch(
            executable: executable, arguments: arguments + guardrail + first, environment: environment, directory: project)
    }
}
