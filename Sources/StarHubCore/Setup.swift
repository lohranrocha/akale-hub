import Foundation

/// O que um Mac precisa ter para o Akale Hub funcionar, e como resolver o que falta.
public struct SetupCheck: Identifiable, Equatable, Sendable {
    public enum ID: Hashable, Sendable {
        case developerTools, gitIdentity, github, ai(ProviderID)
    }

    public enum State: Equatable, Sendable {
        case ready, missing, attention
    }

    public let id: ID
    public let title: String
    public let state: State
    public let detail: String
    /// Comando para rodar no Terminal.
    public var command: String? = nil
    public var link: URL? = nil
}

public struct Setup: Sendable {
    private let environment: [String: String]
    private let xcodeSelect: URL

    public init(environment: [String: String], xcodeSelect: URL = URL(filePath: "/usr/bin/xcode-select")) {
        self.environment = environment
        self.xcodeSelect = xcodeSelect
    }

    private func run(_ executable: URL, _ arguments: [String]) async -> Command.Output? {
        try? await Command.run(executable, arguments, environment: environment, timeout: .seconds(15))
    }

    public func checks(clis: [ProviderID: DetectResult]) async -> [SetupCheck] {
        // Sem as ferramentas de linha de comando, chamar o git abre uma janela de instalação: não chamar.
        let hasTools = await run(xcodeSelect, ["-p"])?.status == 0
        var result = [SetupCheck(
            id: .developerTools, title: "Git (ferramentas de linha de comando da Apple)",
            state: hasTools ? .ready : .missing,
            detail: hasTools ? "Instalado." : "É o que guarda o histórico dos projetos.",
            command: hasTools ? nil : "xcode-select --install")]

        if hasTools { result.append(await identity()) }
        result.append(await github())
        result += ProviderID.allCases.map { ai($0, clis[$0]) }
        return result
    }

    private func identity() async -> SetupCheck {
        let git = Git(environment: environment)
        let home = URL(filePath: environment["HOME"] ?? NSHomeDirectory())
        var values: [String] = []
        for key in ["user.name", "user.email"] {
            let output = try? await git.run(["config", "--global", key], in: home)
            values.append(output?.status == 0 ? output!.stdout.trimmingCharacters(in: .whitespacesAndNewlines) : "")
        }
        let ready = values.allSatisfy { !$0.isEmpty }
        return SetupCheck(
            id: .gitIdentity, title: "Seu nome e e-mail no git", state: ready ? .ready : .missing,
            detail: ready ? "\(values[0]) · \(values[1])" : "Aparecem em cada versão salva. Preencha abaixo.")
    }

    /// Grava no git do usuário, como `git config --global`.
    public func setIdentity(name: String, email: String) async throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains(where: \.isNewline), email.wholeMatch(of: /[^\s@]+@[^\s@]+/) != nil else {
            throw GitError(message: "Informe o nome e um e-mail válido.")
        }
        let git = Git(environment: environment)
        let home = URL(filePath: environment["HOME"] ?? NSHomeDirectory())
        try await git.check(["config", "--global", "user.name", name], in: home)
        try await git.check(["config", "--global", "user.email", email], in: home)
    }

    private func github() async -> SetupCheck {
        let title = "GitHub (opcional, para guardar os projetos na nuvem)"
        let executable = (environment["PATH"] ?? "").split(separator: ":")
            .map { ($0 as NSString).appendingPathComponent("gh") }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
        guard let executable else {
            return SetupCheck(
                id: .github, title: title, state: .attention,
                detail: "Instale o gh, a ferramenta oficial do GitHub (com o Homebrew, ou baixando do site).",
                command: "brew install gh", link: URL(string: "https://cli.github.com"))
        }
        guard await run(URL(filePath: executable), ["auth", "status"])?.status == 0 else {
            return SetupCheck(
                id: .github, title: title, state: .attention, detail: "Entre na sua conta do GitHub.",
                command: "gh auth login && gh auth setup-git")
        }
        let helper = try? await Git(environment: environment).run(
            ["config", "--get-all", "credential.https://github.com.helper"],
            in: URL(filePath: environment["HOME"] ?? NSHomeDirectory()))
        let linked = helper?.stdout.contains("auth git-credential") == true
        return SetupCheck(
            id: .github, title: title, state: linked ? .ready : .attention,
            detail: linked ? "Conectado." : "Conectado ao gh, mas o git ainda não usa esse login para enviar.",
            command: linked ? nil : "gh auth setup-git")
    }

    private func ai(_ id: ProviderID, _ detected: DetectResult?) -> SetupCheck {
        switch detected {
        case .installed(let installation):
            return SetupCheck(
                id: .ai(id), title: id.displayName, state: installation.loginWarning == nil ? .ready : .attention,
                detail: installation.loginWarning ?? "Instalado (\(installation.version)).")
        case .missing(let hint):
            return SetupCheck(
                id: .ai(id), title: id.displayName, state: .attention, detail: hint.note,
                command: hint.command, link: hint.docsURL)
        case .failed(let message, let hint):
            return SetupCheck(
                id: .ai(id), title: id.displayName, state: .attention, detail: message,
                command: hint.command, link: hint.docsURL)
        case nil:
            return SetupCheck(id: .ai(id), title: id.displayName, state: .attention, detail: "Verificando…")
        }
    }

    /// Falta o essencial: git, identidade ou ao menos uma IA instalada.
    public static func isBlocked(_ checks: [SetupCheck]) -> Bool {
        let essential = checks.contains { check in
            (check.id == .developerTools || check.id == .gitIdentity) && check.state == .missing
        }
        let anyAI = checks.contains { check in
            guard case .ai = check.id else { return false }
            // Instalada, ainda que o login mereça atenção.
            return check.command == nil && check.detail != "Verificando…"
        }
        return essential || !anyAI
    }
}
