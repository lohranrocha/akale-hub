import Foundation
import StarHubCore
import Testing

// Tentar de novo depois de parar no meio (auditoria de 2026-12-11, etapa 3).

/// Um `gh` falso: cria uma vez só, como o GitHub, e liga o `origin` do projeto.
private func fakeGitHub(_ sandbox: Published, visibility: String = "PRIVATE") async throws -> GitHub {
    let gh = sandbox.root.appending(path: "gh")
    let created = sandbox.root.appending(path: "criado").path(percentEncoded: false)
    let script = """
        #!/bin/sh
        for a in "$@"; do case "$a" in --source=*) cd "${a#--source=}" ;; esac; done
        case "$1 $2" in
          'repo create')
            if [ -f '\(created)' ]; then echo 'Name already exists on this account' >&2; exit 1; fi
            /usr/bin/touch '\(created)'
            /usr/bin/git remote add origin https://github.com/alguem/um.git ;;
          'repo view') echo '\(visibility)' ;;
          *) echo 'Copyright (c) [year] [fullname]' ;;
        esac
        """
    try Data(script.utf8).write(to: gh)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: gh.path(percentEncoded: false))
    try await sandbox.git.check(["remote", "remove", "origin"], in: sandbox.project)
    return GitHub(environment: ["PATH": sandbox.root.path(percentEncoded: false)])
}

private func options() -> RepositoryOptions {
    var options = RepositoryOptions()
    options.owner = "alguem"
    options.name = "um"
    options.addReadme = true
    options.license = "mit"
    options.gitignore = "Swift"
    return options
}

@Test func criarRepositorioParadoNoMeioTerminaNaSegundaVez() async throws {
    let sandbox = try await Published()
    defer { sandbox.remove() }
    let github = try await fakeGitHub(sandbox)
    // A primeira tentativa cria no GitHub, grava os arquivos e não consegue commitar.
    let lock = sandbox.project.appending(path: ".git/index.lock")
    try Data().write(to: lock)
    await #expect(throws: GitHub.Failure.self) {
        try await github.createRepository(options(), for: sandbox.project, author: "T", git: sandbox.git)
    }
    try FileManager.default.removeItem(at: lock)

    try await github.createRepository(options(), for: sandbox.project, author: "T", git: sandbox.git)

    let committed = try await sandbox.git.check(["ls-tree", "-r", "--name-only", "HEAD"], in: sandbox.project)
    #expect(committed.contains("LICENSE") && committed.contains("README.md"))
    #expect(try await sandbox.git.check(["status", "--porcelain"], in: sandbox.project) == "")
    let ignore = try String(contentsOf: sandbox.project.appending(path: ".gitignore"), encoding: .utf8)
    #expect(ignore.components(separatedBy: "(modelo do GitHub)").count == 2)
}

@Test func naoAproveitaRepositorioDeOutraVisibilidade() async throws {
    let sandbox = try await Published()
    defer { sandbox.remove() }
    let github = try await fakeGitHub(sandbox, visibility: "PUBLIC")
    try await sandbox.git.check(["remote", "add", "origin", "https://github.com/alguem/um.git"], in: sandbox.project)

    await #expect(throws: GitHub.Failure.self) {
        try await github.createRepository(options(), for: sandbox.project, author: "T", git: sandbox.git)
    }
    #expect(!FileManager.default.fileExists(atPath: sandbox.project.appending(path: "README.md").path(percentEncoded: false)))
}

@Test func versaoQueSobrouSoNoMacNaoImpedeFecharDeNovo() async throws {
    let sandbox = try await Published()
    defer { sandbox.remove() }
    _ = try await SessionSaver(git: sandbox.git).save(sandbox.project, message: "")
    // Como se o app tivesse fechado entre criar a versão e enviar.
    try await sandbox.git.check(["tag", "-a", "fase-1", "-m", "Fecha a fase-1"], in: sandbox.project)
    let closer = PhaseCloser(git: sandbox.git)

    try await closer.close(sandbox.project, tag: "fase-1", plan: try await closer.plan(sandbox.project))

    #expect(try await sandbox.git.check(["tag", "--list"], in: sandbox.remote) == "fase-1")
}
