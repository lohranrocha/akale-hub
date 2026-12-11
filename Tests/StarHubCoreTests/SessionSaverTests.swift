import Foundation
import StarHubCore
import Testing

/// Um projeto criado pelo Hub e um repositório local no lugar do GitHub.
private struct Sandbox {
    let root: URL
    let git: Git
    let project: URL
    let remote: URL

    init() async throws {
        root = FileManager.default.temporaryDirectory.appending(path: "starhub-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let config = root.appending(path: "gitconfig")
        try Data("[user]\n\tname = Teste\n\temail = teste@example.com\n".utf8).write(to: config)
        var environment = ProcessInfo.processInfo.environment
        environment["GIT_CONFIG_GLOBAL"] = config.path(percentEncoded: false)
        environment["GIT_CONFIG_NOSYSTEM"] = "1"
        git = Git(environment: environment)
        project = try await Projects(root: root, git: git).create(name: "Um", slug: "um", remote: nil).url
        remote = root.appending(path: "remoto.git", directoryHint: .isDirectory)
        try await git.check(["init", "--bare", "-b", "main", remote.path(percentEncoded: false)], in: root)
    }

    var saver: SessionSaver { SessionSaver(git: git, sizeLimit: 1000) }

    func connect() async throws {
        try await git.check(["remote", "add", "origin", remote.path(percentEncoded: false)], in: project)
    }

    func write(_ path: String, _ content: String = "x\n") throws {
        try Data(content.utf8).write(to: project.appending(path: path))
    }

    func remoteLog() async throws -> [String] {
        try await git.check(["log", "--format=%s"], in: remote).split(separator: "\n").map(String.init)
    }

    func remove() { try? FileManager.default.removeItem(at: root) }
}

@Test func salvaEEnviaDepoisSemNadaNovo() async throws {
    let sandbox = try await Sandbox()
    defer { sandbox.remove() }
    try await sandbox.connect()
    try sandbox.write("nota com espaço é.md")

    let preview = try await sandbox.saver.preview(sandbox.project)
    #expect(preview.branch == "main")
    #expect(preview.files.map(\.path) == ["nota com espaço é.md"])
    #expect(preview.pendingCommits == 1)

    let result = try await sandbox.saver.save(sandbox.project, message: "  Minha nota  ")
    #expect(result.push == .pushed)
    #expect(try await sandbox.remoteLog() == ["Minha nota", "Cria projeto Um"])

    let again = try await sandbox.saver.save(sandbox.project, message: "")
    #expect(again == SessionSaver.Result(commit: .nothingToCommit, push: .nothingToPush))
}

@Test func semRemotoGuardaOCommitEEnviaQuandoHouver() async throws {
    let sandbox = try await Sandbox()
    defer { sandbox.remove() }
    try sandbox.write("a.md")

    let first = try await sandbox.saver.save(sandbox.project, message: "")
    #expect(first.push == .noRemote)
    #expect(first.commit != .nothingToCommit)

    try await sandbox.connect()
    let second = try await sandbox.saver.save(sandbox.project, message: "")
    #expect(second == SessionSaver.Result(commit: .nothingToCommit, push: .pushed))
    #expect(try await sandbox.remoteLog().first?.hasPrefix("Salva sessão de ") == true)
}

@Test func falhaDoEnvioMantemOCommit() async throws {
    let sandbox = try await Sandbox()
    defer { sandbox.remove() }
    try await sandbox.git.check(["remote", "add", "origin", "/caminho/que/nao/existe.git"], in: sandbox.project)
    try sandbox.write("a.md")

    let result = try await sandbox.saver.save(sandbox.project, message: "A")
    guard case .failed = result.push else {
        Issue.record("esperava falha no envio")
        return
    }
    #expect(try await sandbox.git.check(["log", "-1", "--format=%s"], in: sandbox.project) == "A")
}

@Test func arquivoComCaraDeSegredoPedeConfirmacao() async throws {
    let sandbox = try await Sandbox()
    defer { sandbox.remove() }
    // O .gitignore do modelo já deixa .env de fora; estes passariam.
    try sandbox.write(".env")
    try sandbox.write(".npmrc")
    try sandbox.write("grande.bin", String(repeating: "x", count: 2000))

    let preview = try await sandbox.saver.preview(sandbox.project)
    #expect(preview.riskyPaths == [".npmrc", "grande.bin"])

    await #expect(throws: SessionSaver.Refusal.riskyFiles([".npmrc", "grande.bin"])) {
        try await sandbox.saver.save(sandbox.project, message: "")
    }
    #expect(try await sandbox.git.check(["log", "--format=%s"], in: sandbox.project) == "Cria projeto Um")

    let result = try await sandbox.saver.save(sandbox.project, message: "", approvedRisks: preview.riskyPaths)
    #expect(result.commit != .nothingToCommit)
}

@Test func recusaComMergePelaMetadeEForaDeRepositorio() async throws {
    let sandbox = try await Sandbox()
    defer { sandbox.remove() }
    try sandbox.write(".git/MERGE_HEAD", "0000000000000000000000000000000000000000\n")
    await #expect(throws: SessionSaver.Refusal.inProgress("merge")) {
        try await sandbox.saver.preview(sandbox.project)
    }
    await #expect(throws: SessionSaver.Refusal.notRepository) {
        try await sandbox.saver.preview(sandbox.root)
    }
    await #expect(throws: SessionSaver.Refusal.notRepository) {
        try await sandbox.saver.preview(sandbox.project.appending(path: "hub"))
    }
}
