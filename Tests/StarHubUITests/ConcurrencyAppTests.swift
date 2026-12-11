import AppKit
import StarHubCore
import Testing

@testable import StarHubUI

@MainActor
@Test func deteccaoAntigaNaoApagaAContaRecemLida() async throws {
    let sandbox = try Sandbox()
    // Só a primeira consulta de versão demora: é a detecção que fica para trás.
    let slow = sandbox.folder.appending(path: "lenta")
    let claude = sandbox.folder.appending(path: "bin/claude")
    let script = """
        #!/bin/sh
        case "$1" in
          --version) if [ -f '\(slow.path(percentEncoded: false))' ]; then rm '\(slow.path(percentEncoded: false))'; sleep 2; fi; echo 9.9.9 ;;
          auth) echo '{"loggedIn": true, "authMethod": "claude.ai", "email": "ana@exemplo.com"}' ;;
          -p) echo '{"local_command":"usage","result":"Current session: 1% used"}' ;;
        esac
        """
    try Data(script.utf8).write(to: claude)
    let model = await sandbox.model(connecting: false)

    try Data().write(to: slow)
    async let stale: Void = model.detectCLIs()
    try await Task.sleep(for: .milliseconds(500))
    await model.connect(.claude)
    await stale

    guard case .installed(let installation) = model.clis[.claude] else {
        Issue.record("esperava instalada")
        return
    }
    #expect(installation.account.email == "ana@exemplo.com")
    sandbox.remove()
}

@MainActor
@Test func pedirLoginDuasVezesNaoDeixaTerminalSolto() async throws {
    let sandbox = try Sandbox()
    try Data("#!/bin/sh\ncase \"$1\" in --version) echo 9.9.9 ;; login) sleep 30 ;; esac\n".utf8)
        .write(to: sandbox.folder.appending(path: "bin/codex"))
    let model = await sandbox.model(connecting: false)
    model.startLogin(.codex)
    let first = try #require(model.login?.session)
    model.startLogin(.codex)

    #expect(model.login?.session === first)
    await model.finishLogin()
    sandbox.remove()
}

@MainActor
@Test func salvarDuasVezesAoMesmoTempoNaoFalha() async throws {
    let sandbox = try Sandbox()
    let model = await sandbox.model()
    try await model.createProject(name: "Um", slug: "um", remote: "")
    let project = try #require(model.project)
    try Data("a".utf8).write(to: project.url.appending(path: "a.md"))

    async let first = model.saveSession(project, message: "1", approved: [])
    async let second = model.saveSession(project, message: "2", approved: [])
    let results = try await [first, second]

    #expect(results.filter { $0.commit != .nothingToCommit }.count == 1)
    await model.store.terminateAll()
    sandbox.remove()
}
