import Foundation
import StarHubCore
import Testing

/// Pasta com CLIs falsas, usada como `PATH`.
private struct FakeCLIs {
    let folder: URL

    init() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "starhub-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func add(_ name: String, _ body: String) throws {
        let url = folder.appending(path: name)
        try Data("#!/bin/sh\n\(body)\n".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path(percentEncoded: false))
    }

    func provider(_ id: ProviderID, config: HubConfig = HubConfig(), extra: [String: String] = [:]) -> CLIProvider {
        var environment = extra
        environment["PATH"] = folder.path(percentEncoded: false)
        return CLIProvider(id: id, config: config, environment: environment)
    }

    func remove() { try? FileManager.default.removeItem(at: folder) }
}

private let project = URL(filePath: "/tmp/projeto", directoryHint: .isDirectory)

@Test func cliAusenteEnsinaAInstalar() async throws {
    let clis = try FakeCLIs()
    defer { clis.remove() }

    guard case .missing(let hint) = await clis.provider(.codex).detect() else {
        Issue.record("esperava ausente")
        return
    }
    #expect(hint.command == "npm install -g @openai/codex@0.174.0")
    #expect(throws: ProviderMissing.self) { try clis.provider(.codex).launch(in: project, resume: false) }
}

@Test func leVersaoEComparaComAFixada() async throws {
    let clis = try FakeCLIs()
    defer { clis.remove() }
    try clis.add("agy", "echo 1.9.0")

    guard case .installed(let installation) = await clis.provider(.gemini).detect() else {
        Issue.record("esperava instalada")
        return
    }
    #expect(installation.version == "1.9.0")
    #expect(!installation.matchesPin)
    #expect(installation.loginWarning == nil)
}

@Test(arguments: [
    (#"{"loggedIn": true, "authMethod": "claude.ai"}"#, false),
    (#"{"loggedIn": true, "authMethod": "api_key"}"#, true),
    (#"{"loggedIn": false}"#, true),
])
func avisaQuandoOClaudeNaoUsaAAssinatura(status: String, warns: Bool) async throws {
    let clis = try FakeCLIs()
    defer { clis.remove() }
    try clis.add("claude", "if [ \"$1\" = --version ]; then echo '2.1.332 (Claude Code)'; else echo '\(status)'; fi")

    guard case .installed(let installation) = await clis.provider(.claude).detect() else {
        Issue.record("esperava instalada")
        return
    }
    #expect(installation.matchesPin)
    #expect((installation.loginWarning != nil) == warns)
}

@Test func abreComOAmbienteDoUsuarioEComModeloGemini() throws {
    let clis = try FakeCLIs()
    defer { clis.remove() }
    for id in ProviderID.allCases { try clis.add(id.executableName, "exit 0") }
    let extra = [
        "GEMINI_API_KEY": "segredo", "ANTHROPIC_API_KEY": "segredo", "STARHUB_ROOT": "/x",
        "CLAUDECODE": "1", "CLAUDE_CODE_CHILD_SESSION": "1",
    ]

    let gemini = try clis.provider(.gemini, extra: extra).launch(in: project, resume: true)
    #expect(gemini.arguments == ["--model", "gemini-4-neon-high", "--continue"])
    #expect(gemini.directory == project)
    // A forma de entrar é escolha da pessoa: nada é escondido.
    #expect(gemini.environment["GEMINI_API_KEY"] == "segredo")
    #expect(gemini.environment["ANTHROPIC_API_KEY"] == "segredo")
    #expect(gemini.environment["STARHUB_ROOT"] == nil)
    #expect(gemini.environment["CLAUDECODE"] == nil)
    #expect(gemini.environment["CLAUDE_CODE_CHILD_SESSION"] == nil)
    #expect(gemini.environment["AGY_CLI_DISABLE_AUTO_UPDATE"] == "true")

    #expect(try clis.provider(.codex).launch(in: project, resume: true).arguments == ["resume", "--last", "--no-daemon", "-c", "check_for_update_on_startup=false"])
    #expect(try clis.provider(.claude).launch(in: project, resume: false).arguments == [])
    #expect(try clis.provider(.claude).launch(in: project, resume: false, prompt: "a b").arguments == ["a b"])
    #expect(try clis.provider(.gemini).launch(in: project, resume: false, prompt: "oi").arguments.suffix(2) == ["--prompt-interactive", "oi"])
}

@Test func leOAmbienteDoShellIgnorandoMensagens() async throws {
    let clis = try FakeCLIs()
    defer { clis.remove() }
    // Um shell que fala antes de executar, como muitos perfis fazem.
    try clis.add("shell", "echo 'Bem-vindo!'; PATH=/do/shell:/usr/bin:/bin; export PATH; exec /bin/sh -c \"$2\"")

    let environment = await ShellEnvironment.load(base: ["SHELL": clis.folder.appending(path: "shell").path(percentEncoded: false)])
    #expect(environment.warning == nil)
    #expect(environment.variables["PATH"] == "/do/shell:/usr/bin:/bin")
}

@Test func shellTravadoCaiNosLugaresComuns() async throws {
    let clis = try FakeCLIs()
    defer { clis.remove() }
    try clis.add("shell", "trap '' TERM; exec sleep 30")

    let environment = await ShellEnvironment.load(
        base: ["SHELL": clis.folder.appending(path: "shell").path(percentEncoded: false), "HOME": "/Users/teste"],
        timeout: .milliseconds(200))
    #expect(environment.warning != nil)
    #expect(environment.variables["PATH"]?.hasPrefix("/Users/teste/.local/bin:") == true)
}

@Test func avisaPeloNomeDaChaveSoDaIAQueAUsa() {
    let variables = ["ANTHROPIC_API_KEY": "segredo", "OPENAI_API_KEY": "", "PATH": "/bin"]
    #expect(ShellEnvironment.billingKeys(for: .claude, in: variables) == ["ANTHROPIC_API_KEY"])
    #expect(ShellEnvironment.billingKeys(for: .codex, in: variables) == [])
    #expect(ShellEnvironment.billingKeys(for: .gemini, in: variables) == [])
}

@Test(arguments: [
    ("2.1.332", false), ("2.1.400", false), ("2.2.0", false), ("10.0.0", false), ("2.1.99", true), ("1.9.999", true),
])
func soVersaoMaisAntigaPedeAtencao(version: String, outdated: Bool) {
    let installation = Installation(
        version: version, pinnedVersion: "2.1.332", executable: URL(filePath: "/x"), loginWarning: nil)
    #expect(installation.isOutdated == outdated)
}

@Test func leAContaDoClaudeEEscondeOEmail() async throws {
    let clis = try FakeCLIs()
    defer { clis.remove() }
    let status = #"{"loggedIn": true, "authMethod": "claude.ai", "email": "ana@exemplo.com", "subscriptionType": "max"}"#
    try clis.add("claude", "if [ \"$1\" = --version ]; then echo 2.1.332; else echo '\(status)'; fi")

    guard case .installed(let installation) = await clis.provider(.claude).detect() else {
        Issue.record("esperava instalada")
        return
    }
    #expect(installation.account == Account(loggedIn: true, email: "ana@exemplo.com", plan: "Max"))
    #expect(Account.masked("ana@exemplo.com") == "a•••@exemplo.com")
    #expect(Account.masked("sem-arroba") == "•••")
}
