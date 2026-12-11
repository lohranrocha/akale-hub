import Foundation
import StarHubCore
import Testing

@Test func dizOQueSoExisteNoMac() async throws {
    let sandbox = try await Published()
    defer { sandbox.remove() }
    let removal = ProjectRemoval(root: sandbox.root, git: sandbox.git)
    func project() throws -> ProjectSummary {
        try #require(Projects(root: sandbox.root, git: sandbox.git).list().first)
    }

    try sandbox.write("novo.md", "x")
    #expect(await removal.atRisk(try project()) == [
        "Versões ainda não enviadas ao GitHub: 1.", "Arquivos alterados e não salvos: 1.",
    ])
    _ = try await SessionSaver(git: sandbox.git).save(sandbox.project, message: "")
    #expect(await removal.atRisk(try project()) == [])
    try await sandbox.git.check(["remote", "remove", "origin"], in: sandbox.project)
    #expect(await removal.atRisk(try project()) == ["Sem repositório no GitHub: a única cópia é a deste Mac."])
}

@Test(arguments: ["", "..", "projetos", "projetos/um/hub", "projetos/.criando-x", "projetos/um/../..", "outra/um"])
func soExcluiPastaDeProjeto(path: String) {
    let root = URL(filePath: "/tmp/raiz", directoryHint: .isDirectory)
    #expect(throws: ProjectRemoval.Refusal.self) {
        try ProjectRemoval(root: root).remove(root.appending(path: path)) { _ in
            Issue.record("não podia excluir \(path)")
        }
    }
}
