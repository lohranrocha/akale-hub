import Foundation
import StarHubCore
import Testing

private func project() async throws -> (root: URL, project: URL, remote: URL, git: Git) {
    let root = FileManager.default.temporaryDirectory.appending(path: "starhub-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let config = root.appending(path: "gitconfig")
    try Data("[user]\n\tname = T\n\temail = t@example.com\n".utf8).write(to: config)
    var environment = ProcessInfo.processInfo.environment
    environment["GIT_CONFIG_GLOBAL"] = config.path(percentEncoded: false)
    environment["GIT_CONFIG_NOSYSTEM"] = "1"
    let git = Git(environment: environment)
    let project = try await Projects(root: root, git: git).create(name: "Um", slug: "um", remote: nil).url
    let remote = root.appending(path: "remoto.git", directoryHint: .isDirectory)
    try await git.check(["init", "--bare", "-b", "main", remote.path(percentEncoded: false)], in: root)
    try await git.check(["remote", "add", "origin", remote.path(percentEncoded: false)], in: project)
    return (root, project, remote, git)
}

@Test func fecharFaseRegistraEMarcaAVersaoNoRemoto() async throws {
    let (root, folder, remote, git) = try await project()
    defer { try? FileManager.default.removeItem(at: root) }
    let closer = PhaseCloser(git: git)

    let plan = try await closer.plan(folder)
    #expect(plan.suggestedTag == "fase-1")
    #expect(plan.openTasks.count == 1)
    #expect(plan.openCriteria == ["_Critério que dá para conferir de fora_"])

    // Antes de salvar, não fecha.
    await #expect(throws: PhaseCloser.Refusal.unsavedWork) { try await closer.close(folder, tag: "fase-1", plan: plan) }
    _ = try await SessionSaver(git: git).save(folder, message: "")

    try await closer.close(folder, tag: "fase-1", plan: plan)
    #expect(try await git.check(["tag", "--list"], in: remote) == "fase-1")
    let head = try await git.check(["rev-parse", "HEAD"], in: folder)
    #expect(try await git.check(["rev-parse", "fase-1^{commit}"], in: remote) == head)
    let diary = try String(contentsOf: folder.appending(path: "hub/decisoes.md"), encoding: .utf8)
    let closed = try #require(diary.range(of: "Fase fechada (fase-1)"))
    let created = try #require(diary.range(of: "Projeto criado no Akale Hub"))
    #expect(closed.lowerBound < created.lowerBound)

    #expect(try await closer.plan(folder).suggestedTag == "fase-2")
    await #expect(throws: PhaseCloser.Refusal.tagExists) { try await closer.close(folder, tag: "fase-1", plan: plan) }
}

@Test(arguments: ["", "-f", "a b", "a..b", "x.", "refs/heads/main"])
func nomeDeVersaoInvalidoNaoFazNada(tag: String) async throws {
    let (root, folder, _, git) = try await project()
    defer { try? FileManager.default.removeItem(at: root) }
    let plan = try await PhaseCloser(git: git).plan(folder)

    await #expect(throws: PhaseCloser.Refusal.invalidTag) { try await PhaseCloser(git: git).close(folder, tag: tag, plan: plan) }
    #expect(try await git.check(["tag", "--list"], in: folder) == "")
}

@Test func tagRecusadaPeloRemotoNaoDeixaAFaseMeioFechada() async throws {
    let (root, folder, remote, git) = try await project()
    defer { try? FileManager.default.removeItem(at: root) }
    _ = try await SessionSaver(git: git).save(folder, message: "")
    let published = try await git.check(["rev-parse", "main"], in: remote)
    let hook = remote.appending(path: "hooks/update")
    try Data("#!/bin/sh\ncase \"$1\" in refs/tags/*) exit 1 ;; esac\n".utf8).write(to: hook)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hook.path(percentEncoded: false))
    let closer = PhaseCloser(git: git)
    let plan = try await closer.plan(folder)

    await #expect(throws: PhaseCloser.Refusal.self) { try await closer.close(folder, tag: "fase-1", plan: plan) }
    // Nada chegou: nem a tag, nem o registro no diário.
    #expect(try await git.check(["rev-parse", "main"], in: remote) == published)
    #expect(try await git.check(["tag", "--list"], in: folder) == "")

    try FileManager.default.removeItem(at: hook)
    try await closer.close(folder, tag: "fase-1", plan: plan)
    #expect(try await git.check(["tag", "--list"], in: remote) == "fase-1")
    let diary = try String(contentsOf: folder.appending(path: "hub/decisoes.md"), encoding: .utf8)
    #expect(diary.components(separatedBy: "Fase fechada (fase-1)").count == 2)
}

@Test func tagAbsurdaNaoDerrubaASugestao() async throws {
    let (root, folder, _, git) = try await project()
    defer { try? FileManager.default.removeItem(at: root) }
    try await git.check(["tag", "fase-\(Int.max)"], in: folder)
    #expect(try await PhaseCloser(git: git).plan(folder).suggestedTag == "fase-1")
}
