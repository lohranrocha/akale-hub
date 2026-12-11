import Foundation
import StarHubCore
import Testing

// Duas coisas ao mesmo tempo (auditoria de 2026-12-11, etapa 2).

@Test func commitDeUmaIANoMeioDoFecharFaseNaoEhPublicado() async throws {
    let sandbox = try await Published()
    defer { sandbox.remove() }
    let (git, project) = (sandbox.git, sandbox.project)
    _ = try await SessionSaver(git: git).save(project, message: "")
    let closer = PhaseCloser(git: git) {
        try Data("segredo da IA".utf8).write(to: project.appending(path: "intruso.md"))
        try await git.check(["add", "intruso.md"], in: project)
        try await git.check(["commit", "-m", "da IA"], in: project)
    }
    try await closer.close(project, tag: "fase-1", plan: try await closer.plan(project))

    let published = try await git.check(["ls-tree", "-r", "--name-only", "main"], in: sandbox.remote)
    #expect(!published.contains("intruso.md"))
    #expect(try await git.check(["rev-parse", "fase-1^{commit}"], in: sandbox.remote)
        == git.check(["rev-parse", "main"], in: sandbox.remote))
    // O commit da IA continua no Mac, para ser conferido no próximo Salvar sessão.
    #expect(try await git.check(["log", "--format=%s", "-1"], in: project) == "da IA")
}

@Test func planoQueMudouDepoisDeMostradoNaoFecha() async throws {
    let sandbox = try await Published()
    defer { sandbox.remove() }
    let (git, project) = (sandbox.git, sandbox.project)
    let closer = PhaseCloser(git: git)
    let seen = try await closer.plan(project)
    // Uma tarefa nova aparece enquanto a janela está aberta.
    let backlog = project.appending(path: "hub/backlog.md")
    let text = try String(contentsOf: backlog, encoding: .utf8) + "| F1-09 | Nova | Claude | m | a | a fazer |\n"
    try Data(text.utf8).write(to: backlog)
    _ = try await SessionSaver(git: git).save(project, message: "")

    await #expect(throws: PhaseCloser.Refusal.planChanged) { try await closer.close(project, tag: "fase-1", plan: seen) }
    #expect(try await git.check(["tag", "--list"], in: sandbox.remote) == "")
}

@Test func outroGitEmUsoNaoDeixaOIndicePelaMetade() async throws {
    let sandbox = try await Published()
    defer { sandbox.remove() }
    try sandbox.write("a.md", "a")
    try sandbox.write(".git/index.lock", "")

    await #expect(throws: SessionSaver.Refusal.gitBusy) { try await SessionSaver(git: sandbox.git).save(sandbox.project, message: "") }
    try FileManager.default.removeItem(at: sandbox.project.appending(path: ".git/index.lock"))
    #expect(try await sandbox.git.check(["log", "--format=%s"], in: sandbox.project) == "Cria projeto Um")
}

@Test func travaPassageiraDeOutroGitEhEsperada() async throws {
    let sandbox = try await Published()
    defer { sandbox.remove() }
    try sandbox.write("a.md", "a")
    let lock = sandbox.project.appending(path: ".git/index.lock")
    try Data().write(to: lock)
    let release = Task {
        try await Task.sleep(for: .milliseconds(600))
        try FileManager.default.removeItem(at: lock)
    }

    #expect(try await SessionSaver(git: sandbox.git).save(sandbox.project, message: "").push == .pushed)
    try await release.value
}
