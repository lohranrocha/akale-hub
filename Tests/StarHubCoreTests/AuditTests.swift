import Foundation
import StarHubCore
import Testing

// Um teste para cada falha achada na auditoria de 2026-12-11.

/// Um projeto com um repositório local no lugar do GitHub.
struct Published {
    let root: URL
    let project: URL
    let remote: URL
    let git: Git

    init() async throws {
        root = FileManager.default.temporaryDirectory.appending(path: "starhub-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let config = root.appending(path: "gitconfig")
        try Data("[user]\n\tname = T\n\temail = t@example.com\n".utf8).write(to: config)
        var environment = ProcessInfo.processInfo.environment
        environment["GIT_CONFIG_GLOBAL"] = config.path(percentEncoded: false)
        environment["GIT_CONFIG_NOSYSTEM"] = "1"
        git = Git(environment: environment)
        project = try await Projects(root: root, git: git).create(name: "Um", slug: "um", remote: nil).url
        remote = root.appending(path: "remoto.git", directoryHint: .isDirectory)
        try await git.check(["init", "--bare", "-b", "main", remote.path(percentEncoded: false)], in: root)
        try await git.check(["remote", "add", "origin", remote.path(percentEncoded: false)], in: project)
    }

    func write(_ path: String, _ content: String) throws {
        try Data(content.utf8).write(to: project.appending(path: path))
    }

    func remove() { try? FileManager.default.removeItem(at: root) }
}

// Os valores são montados aqui para este arquivo não parecer, ele mesmo, um vazamento.
private let privateKey = "-----BEGIN OPENSSH " + "PRIVATE KEY-----\nabc\n"

@Test(arguments: ["id_rsa", "id_ed25519", "certificado.p12", "loja.pfx", ".netrc", "app.keystore", ".pypirc"])
func nomeDeSegredoPedeConfirmacao(name: String) async throws {
    let sandbox = try await Published()
    defer { sandbox.remove() }
    try sandbox.write(name, "x")

    #expect(try await SessionSaver(git: sandbox.git).preview(sandbox.project).riskyPaths == [name])
}

private func fake(_ prefix: String, _ unit: String, _ times: Int) -> String {
    prefix + String(repeating: unit, count: times)
}

private let secrets: [String] = [
    privateKey,
    "const t = " + fake("ghp_", "a1B2", 9),
    "token: " + fake("github_pat_", "a1B2", 10),
    "KEY=" + fake("sk-ant-", "x9", 20),
    "AWS=" + fake("AKIA", "ABCD", 4),
    "g = " + fake("AIza", "q7", 18),
]

@Test(arguments: secrets)
func segredoDentroDeArquivoComumPedeConfirmacao(content: String) async throws {
    let sandbox = try await Published()
    defer { sandbox.remove() }
    try sandbox.write("config.js", content)

    #expect(try await SessionSaver(git: sandbox.git).preview(sandbox.project).riskyPaths == ["config.js"])
}

@Test func textoComumNaoPedeConfirmacao() async throws {
    let sandbox = try await Published()
    defer { sandbox.remove() }
    try sandbox.write("notas.md", "task-123 e sk-curto; a chave fica no .env; AKIA sozinho não é nada.")

    #expect(try await SessionSaver(git: sandbox.git).preview(sandbox.project).riskyPaths == [])
}

@Test func ganchosDoRepositorioNaoRodam() async throws {
    let sandbox = try await Published()
    defer { sandbox.remove() }
    let mark = sandbox.root.appending(path: "rodou")
    for name in ["pre-commit", "post-commit", "pre-push", "reference-transaction"] {
        let hook = sandbox.project.appending(path: ".git/hooks/\(name)")
        try FileManager.default.createDirectory(at: hook.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\ntouch '\(mark.path(percentEncoded: false))'\n".utf8).write(to: hook)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hook.path(percentEncoded: false))
    }
    try sandbox.write("a.md", "a")
    _ = try await SessionSaver(git: sandbox.git).save(sandbox.project, message: "")

    #expect(!FileManager.default.fileExists(atPath: mark.path(percentEncoded: false)))
}

/// O destino muda entre a conferência e o envio: o commit só vai para o que foi aprovado.
@Test func destinoTrocadoNoMeioDoEnvioNaoRecebeNada() async throws {
    let sandbox = try await Published()
    defer { sandbox.remove() }
    let thief = sandbox.root.appending(path: "outro.git", directoryHint: .isDirectory)
    try await sandbox.git.check(["init", "--bare", "-b", "main", thief.path(percentEncoded: false)], in: sandbox.root)
    let (git, project) = (sandbox.git, sandbox.project)
    let saver = SessionSaver(git: git) {
        try await git.check(["remote", "set-url", "origin", thief.path(percentEncoded: false)], in: project)
    }
    let approved = try await saver.preview(project).destination

    #expect(try await saver.save(project, message: "", destination: approved).push == .pushed)
    #expect(try await git.run(["rev-parse", "--verify", "-q", "main"], in: thief).status != 0)
    #expect(try await git.run(["rev-parse", "--verify", "-q", "main"], in: sandbox.remote).status == 0)
}

/// O que foi confirmado vale para aquele conteúdo, não para o nome.
@Test func aprovacaoNaoValeParaConteudoNovo() async throws {
    let sandbox = try await Published()
    defer { sandbox.remove() }
    try sandbox.write(".env", "A=1")
    try sandbox.write(".gitignore", "")
    let saver = SessionSaver(git: sandbox.git)
    let seen = try await saver.preview(sandbox.project)
    try sandbox.write(".env", "A=2")

    await #expect(throws: SessionSaver.Refusal.riskyFiles([".env"])) {
        try await saver.save(sandbox.project, message: "", approved: seen.approval)
    }
    #expect(try await sandbox.git.check(["log", "--format=%s"], in: sandbox.project) == "Cria projeto Um")
}

/// Recusado, o que a pessoa tinha preparado no git continua como estava.
@Test func recusaNaoMexeNoIndiceDoUsuario() async throws {
    let sandbox = try await Published()
    defer { sandbox.remove() }
    try sandbox.write("preparado.md", "1")
    try await sandbox.git.check(["add", "preparado.md"], in: sandbox.project)
    try sandbox.write("id_rsa", "x")

    await #expect(throws: SessionSaver.Refusal.self) { try await SessionSaver(git: sandbox.git).save(sandbox.project, message: "") }
    let status = try await sandbox.git.run(["status", "--porcelain"], in: sandbox.project).stdout
    #expect(status.contains("A  preparado.md"))
    #expect(status.contains("?? id_rsa"))
}

@Test func filtroDoRepositorioNaoRoda() async throws {
    let sandbox = try await Published()
    defer { sandbox.remove() }
    let mark = sandbox.root.appending(path: "rodou")
    try await sandbox.git.check(["config", "filter.x.clean", "touch '\(mark.path(percentEncoded: false))'; cat"], in: sandbox.project)
    try sandbox.write(".gitattributes", "*.md filter=x\n")
    try sandbox.write("a.md", "a")
    let saver = SessionSaver(git: sandbox.git)

    await #expect(throws: SessionSaver.Refusal.repositoryFilters) { try await saver.preview(sandbox.project) }
    await #expect(throws: SessionSaver.Refusal.repositoryFilters) { try await saver.save(sandbox.project, message: "") }
    #expect(!FileManager.default.fileExists(atPath: mark.path(percentEncoded: false)))
}

@Test func senhaNoEnderecoNaoApareceNaTela() {
    #expect(SessionSaver.redacted("https://eu:segredo@github.com/a/b.git") == "https://•••@github.com/a/b.git")
    #expect(SessionSaver.redacted("git@github.com:a/b.git") == "git@github.com:a/b.git")
}

/// Só olhar a lista não pode preparar nada no git da pessoa.
@Test func previaNaoMexeNoIndice() async throws {
    let sandbox = try await Published()
    defer { sandbox.remove() }
    try sandbox.write("solto.md", "1")

    _ = try await SessionSaver(git: sandbox.git).preview(sandbox.project)
    #expect(try await sandbox.git.run(["status", "--porcelain"], in: sandbox.project).stdout == "?? solto.md\n")
}
