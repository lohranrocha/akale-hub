import Foundation
import StarHubCore
import Testing

/// Um Mac de mentira: pasta pessoal vazia e só os programas que o teste puser.
private struct FakeMac {
    let home: URL

    init() throws {
        home = FileManager.default.temporaryDirectory.appending(path: "starhub-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }

    func add(_ name: String, _ body: String) throws -> URL {
        let url = home.appending(path: name)
        try Data("#!/bin/sh\n\(body)\n".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path(percentEncoded: false))
        return url
    }

    func setup(tools: Bool) throws -> Setup {
        let select = try add("xcode-select", tools ? "exit 0" : "exit 2")
        return Setup(
            environment: [
                "HOME": home.path(percentEncoded: false), "PATH": home.path(percentEncoded: false),
                "GIT_CONFIG_GLOBAL": home.appending(path: "gitconfig").path(percentEncoded: false),
                "GIT_CONFIG_NOSYSTEM": "1",
            ],
            xcodeSelect: select)
    }

    func remove() { try? FileManager.default.removeItem(at: home) }
}

private let installed = DetectResult.installed(
    Installation(version: "1.0.0", pinnedVersion: "1.0.0", executable: URL(filePath: "/x"), loginWarning: nil))

@Test func macSemNadaDizOQueFaltaSemChamarOGit() async throws {
    let mac = try FakeMac()
    defer { mac.remove() }
    let checks = try await mac.setup(tools: false).checks(clis: [:])

    #expect(checks.first?.command == "xcode-select --install")
    #expect(!checks.contains { $0.id == .gitIdentity })
    #expect(checks.first { $0.id == .github }?.command == "brew install gh")
    #expect(Setup.isBlocked(checks))
}

@Test func preencherAIdentidadeDestrava() async throws {
    let mac = try FakeMac()
    defer { mac.remove() }
    let setup = try mac.setup(tools: true)
    _ = try mac.add("gh", "exit 1")

    var checks = await setup.checks(clis: [.claude: installed])
    #expect(checks.first { $0.id == .gitIdentity }?.state == .missing)
    #expect(checks.first { $0.id == .github }?.command == "gh auth login && gh auth setup-git")
    #expect(Setup.isBlocked(checks))

    await #expect(throws: GitError.self) { try await setup.setIdentity(name: "Ana", email: "sem-arroba") }
    try await setup.setIdentity(name: " Ana ", email: "ana@example.com")
    checks = await setup.checks(clis: [.claude: installed])
    #expect(checks.first { $0.id == .gitIdentity }?.detail == "Ana · ana@example.com")
    // GitHub é opcional: não trava.
    #expect(!Setup.isBlocked(checks))

    // Logado no gh, mas o git ainda sem usar o login.
    _ = try mac.add("gh", "exit 0")
    let github = await setup.checks(clis: [:]).first { $0.id == .github }
    #expect(github?.command == "gh auth setup-git")
}
