import CryptoKit
import Foundation
import StarHubCore
import Testing

/// Raiz temporária e git isolado da configuração do Mac.
private struct Sandbox {
    let root: URL
    let git: Git

    init(identity: Bool = true) throws {
        root = FileManager.default.temporaryDirectory.appending(path: "starhub-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let config = root.appending(path: "gitconfig")
        try Data((identity ? "[user]\n\tname = Teste\n\temail = teste@example.com\n" : "").utf8).write(to: config)
        var environment = ProcessInfo.processInfo.environment
        environment["GIT_CONFIG_GLOBAL"] = config.path(percentEncoded: false)
        environment["GIT_CONFIG_NOSYSTEM"] = "1"
        git = Git(environment: environment)
    }

    var projects: Projects { Projects(root: root, git: git) }
    func remove() { try? FileManager.default.removeItem(at: root) }
    func folder() -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: root.appending(path: "projetos").path(percentEncoded: false))) ?? []
    }
}

@Test func criaPastaRepositorioEArquivosHub() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.remove() }

    let project = try await sandbox.projects.create(
        name: "Meu Projeto", slug: "meu-projeto", remote: "git@github.com:alguem/meu-projeto.git")

    #expect(project.name == "Meu Projeto")
    #expect(project.hasHub)
    #expect(project.isGitRepo)
    #expect(await sandbox.projects.branch(of: project) == "main")
    #expect(try await sandbox.git.check(["status", "--porcelain"], in: project.url) == "")
    #expect(try await sandbox.git.check(["log", "--format=%s"], in: project.url) == "Cria projeto Meu Projeto")
    #expect(try await sandbox.git.check(["remote", "get-url", "origin"], in: project.url) == "git@github.com:alguem/meu-projeto.git")
    #expect(sandbox.projects.list().map(\.slug) == ["meu-projeto"])

    let claude = try String(contentsOf: project.url.appending(path: "CLAUDE.md"), encoding: .utf8)
    let agents = try String(contentsOf: project.url.appending(path: "AGENTS.md"), encoding: .utf8)
    #expect(claude == agents)
    #expect(claude.contains("# Meu Projeto"))
    #expect(!claude.contains("{{"))
}

@Test func hashDoCabecalhoCobreOCorpo() throws {
    let file = try #require(ContextFiles.generate(from: "# A\r\ntexto\r\n")["CLAUDE.md"])
    let newline = try #require(file.firstIndex(of: "\n"))
    let body = String(file[file.index(after: newline)...])
    let hash = SHA256.hash(data: Data(body.utf8)).map { String(format: "%02x", $0) }.joined()
    #expect(file.hasPrefix("<!-- Gerado"))
    #expect(file[..<newline].contains("sha256:\(hash)"))
    #expect(!file.contains("\r"))
}

@Test func naoSobrescreveProjetoNemDeixaSobra() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.remove() }
    _ = try await sandbox.projects.create(name: "Um", slug: "um", remote: nil)

    await #expect(throws: ProjectError.alreadyExists) {
        _ = try await sandbox.projects.create(name: "Outro", slug: "um", remote: nil)
    }
    #expect(sandbox.folder() == ["um"])
    #expect(sandbox.projects.list().first?.name == "Um")
}

@Test func semIdentidadeNoGitNaoCriaNada() async throws {
    let sandbox = try Sandbox(identity: false)
    defer { sandbox.remove() }

    await #expect(throws: ProjectError.missingGitIdentity) {
        _ = try await sandbox.projects.create(name: "Um", slug: "um", remote: nil)
    }
    #expect(sandbox.folder().isEmpty)
}

@Test func pastaSemHubNemGitAparecePeloNome() throws {
    let sandbox = try Sandbox()
    defer { sandbox.remove() }
    for name in ["solto", ".criando-x"] {
        try FileManager.default.createDirectory(
            at: sandbox.root.appending(path: "projetos/\(name)"), withIntermediateDirectories: true)
    }

    let list = sandbox.projects.list()
    #expect(list.map(\.name) == ["solto"])
    #expect(list.first?.hasHub == false)
    #expect(list.first?.isGitRepo == false)
}

@Test(arguments: [("Ação & Café 2", "acao-cafe-2"), ("  --StarHub--  ", "starhub"), ("日本", "")])
func sugereNomeDePasta(name: String, expected: String) {
    #expect(Projects.slug(from: name) == expected)
}

@Test(arguments: ["", "Maiuscula", "-x", "com1", "a/b", "..", String(repeating: "a", count: 64)])
func recusaNomeDePasta(slug: String) {
    #expect(!Projects.isValid(slug: slug))
}

@Test(arguments: ["https://github.com/a/b.git", "ssh://git@github.com/a/b.git", "git@github.com:a/b.git"])
func aceitaURL(remote: String) {
    #expect(Projects.isValid(remote: remote))
}

@Test(arguments: ["-x", "ext::sh -c x", "file:///tmp/x", "https://usuario:token@github.com/a/b", "git@-x:a", "http://github.com/a/b"])
func recusaURL(remote: String) {
    #expect(!Projects.isValid(remote: remote))
}

/// O app é público: um projeto novo não pode nascer com o nome de quem o escreveu.
@Test func projetoNovoNaoLevaNomeDeNinguem() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.remove() }
    let project = try await sandbox.projects.create(name: "Um", slug: "um", remote: nil)

    for file in ["hub/contexto.md", "hub/backlog.md", "hub/decisoes.md", "CLAUDE.md"] {
        let content = try String(contentsOf: project.url.appending(path: file), encoding: .utf8)
        #expect(!content.contains("Quem opinou:") || content.contains("Quem opinou: o dono do projeto."), "\(file)")
    }
}
