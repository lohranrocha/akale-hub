import Foundation
import StarHubCore
import Testing

/// Um `gh` falso, que anota as chamadas, e um projeto com git próprio.
private struct Sandbox {
    let root: URL
    let project: URL
    let github: GitHub
    let git: Git

    init(ghBody: String = "") async throws {
        root = FileManager.default.temporaryDirectory.appending(path: "starhub-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let gh = root.appending(path: "gh")
        let log = root.appending(path: "log").path(percentEncoded: false)
        let script = """
            #!/bin/sh
            echo "$@" >> '\(log)'
            \(ghBody)
            case "$2" in
              licenses/mit) echo 'Copyright (c) [year] [fullname]' ;;
              gitignore/templates/Swift) echo '*.xcuserstate' ;;
            esac
            """
        try Data(script.utf8).write(to: gh)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: gh.path(percentEncoded: false))
        github = GitHub(environment: ["PATH": root.path(percentEncoded: false)])

        let config = root.appending(path: "gitconfig")
        try Data("[user]\n\tname = Teste\n\temail = teste@example.com\n".utf8).write(to: config)
        var environment = ProcessInfo.processInfo.environment
        environment["GIT_CONFIG_GLOBAL"] = config.path(percentEncoded: false)
        environment["GIT_CONFIG_NOSYSTEM"] = "1"
        git = Git(environment: environment)
        project = try await Projects(root: root, git: git).create(name: "Um", slug: "um", remote: nil).url
    }

    func calls() -> [String] {
        let log = (try? String(contentsOf: root.appending(path: "log"), encoding: .utf8)) ?? ""
        return log.split(separator: "\n").map(String.init)
    }

    func read(_ path: String) throws -> String { try String(contentsOf: project.appending(path: path), encoding: .utf8) }
    func remove() { try? FileManager.default.removeItem(at: root) }
}

private func options() -> RepositoryOptions {
    var options = RepositoryOptions()
    options.owner = "alguem"
    options.name = "um"
    return options
}

@Test func porPadraoCriaPrivadoSemArquivosNovos() async throws {
    let sandbox = try await Sandbox()
    defer { sandbox.remove() }

    try await sandbox.github.createRepository(options(), for: sandbox.project, author: "Teste", git: sandbox.git)

    #expect(sandbox.calls().count == 1)
    #expect(sandbox.calls()[0].hasPrefix("repo create alguem/um --private --source="))
    #expect(try await sandbox.git.check(["log", "--format=%s"], in: sandbox.project) == "Cria projeto Um")
}

@Test func levaAsOpcoesECriaOsArquivos() async throws {
    let sandbox = try await Sandbox()
    defer { sandbox.remove() }
    var all = options()
    all.description = "Minha descrição"
    all.homepage = "https://exemplo.com"
    all.isPublic = true
    all.addReadme = true
    all.license = "mit"
    all.gitignore = "Swift"
    all.issues = false
    all.wiki = false
    try Data("trabalho em andamento\n".utf8).write(to: sandbox.project.appending(path: "rascunho.md"))

    try await sandbox.github.createRepository(all, for: sandbox.project, author: "Fulano", git: sandbox.git)

    let create = try #require(sandbox.calls().first { $0.hasPrefix("repo create") })
    for flag in ["--public", "--description=Minha descrição", "--homepage=https://exemplo.com", "--disable-issues", "--disable-wiki"] {
        #expect(create.contains(flag), "\(flag)")
    }
    #expect(try sandbox.read("README.md") == "# um\n\nMinha descrição\n")
    #expect(try sandbox.read("LICENSE").contains("Fulano"))
    #expect(try !sandbox.read("LICENSE").contains("[year]"))
    #expect(try sandbox.read(".gitignore").contains(".env"))
    #expect(try sandbox.read(".gitignore").contains("*.xcuserstate"))
    // O que o usuário ainda não salvou fica fora desse commit.
    #expect(try await sandbox.git.check(["status", "--porcelain"], in: sandbox.project) == "?? rascunho.md")
}

@Test func mostraOMotivoENaoCriaArquivosQuandoOGitHubRecusa() async throws {
    let sandbox = try await Sandbox(ghBody: "if [ \"$1\" = repo ]; then echo 'Name already exists' >&2; exit 1; fi")
    defer { sandbox.remove() }
    var wanted = options()
    wanted.addReadme = true

    let error = await #expect(throws: GitHub.Failure.self) {
        try await sandbox.github.createRepository(wanted, for: sandbox.project, author: "T", git: sandbox.git)
    }
    #expect(error?.message.contains("Name already exists") == true)
    #expect(!FileManager.default.fileExists(atPath: sandbox.project.appending(path: "README.md").path(percentEncoded: false)))
}

@Test(arguments: ["", "-x", "a b", "a/b", "..", "ação"])
func recusaNomeDeRepositorio(name: String) async throws {
    let sandbox = try await Sandbox()
    defer { sandbox.remove() }
    var bad = options()
    bad.name = name

    await #expect(throws: GitHub.Failure.self) {
        try await sandbox.github.createRepository(bad, for: sandbox.project, author: "T", git: sandbox.git)
    }
    #expect(sandbox.calls().isEmpty)
}

@Test func terminalComumAbreComOAmbienteDoUsuario() {
    let launch = SessionKind.shellLaunch(
        in: URL(filePath: "/tmp/p"), environment: ["SHELL": "/bin/zsh", "OPENAI_API_KEY": "segredo"])
    #expect(launch.arguments == ["-l"])
    #expect(launch.environment["OPENAI_API_KEY"] == "segredo")
}
