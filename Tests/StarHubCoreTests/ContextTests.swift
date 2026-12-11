import Foundation
import StarHubCore
import Testing

private func makeProject() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "starhub-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: url.appending(path: "hub"), withIntermediateDirectories: true)
    try Data("# A\n".utf8).write(to: url.appending(path: "hub/contexto.md"))
    return url
}

private func read(_ project: URL, _ path: String) throws -> String {
    try String(contentsOf: project.appending(path: path), encoding: .utf8)
}

@Test func salvarAtualizaOsDoisGerados() throws {
    let project = try makeProject()
    defer { try? FileManager.default.removeItem(at: project) }

    // Na primeira vez os gerados não existem; na segunda, são os nossos.
    try ProjectContext.save("# B\r\n", original: "# A\n", in: project)
    try ProjectContext.save("# C\n", original: "# B\n", in: project)

    #expect(try read(project, "hub/contexto.md") == "# C\n")
    #expect(try read(project, "CLAUDE.md") == read(project, "AGENTS.md"))
    #expect(try read(project, "CLAUDE.md").contains("# C"))
}

@Test func naoSobrescreveContextoQueMudouEmDisco() throws {
    let project = try makeProject()
    defer { try? FileManager.default.removeItem(at: project) }

    #expect(throws: ContextSaveError.conflict) {
        try ProjectContext.save("# meu\n", original: "# antigo\n", in: project)
    }
    #expect(try read(project, "hub/contexto.md") == "# A\n")
}

@Test(arguments: ["memória que a CLI acrescentou\n", ""])
func geradoEditadoAMaoPedeConfirmacao(extra: String) throws {
    let project = try makeProject()
    defer { try? FileManager.default.removeItem(at: project) }
    try ProjectContext.save("# B\n", original: "# A\n", in: project)
    // Com texto: acrescentado ao nosso. Sem texto: arquivo sem o cabeçalho.
    let edited = extra.isEmpty ? "escrito à mão\n" : try read(project, "AGENTS.md") + extra
    try Data(edited.utf8).write(to: project.appending(path: "AGENTS.md"))

    #expect(throws: ContextSaveError.generatedEdited([EditedFile(name: "AGENTS.md", content: edited)])) {
        try ProjectContext.save("# C\n", original: "# B\n", in: project)
    }
    #expect(try read(project, "hub/contexto.md") == "# B\n")
    #expect(try read(project, "AGENTS.md") == edited)

    try ProjectContext.save("# C\n", original: "# B\n", in: project, overwriteEdited: true)
    #expect(try read(project, "AGENTS.md").contains("# C"))
}

@Test func fimDeLinhaDoWindowsNaoContaComoEdicao() throws {
    let file = try #require(ContextFiles.generate(from: "# A\nlinha\n")["CLAUDE.md"])
    #expect(ContextFiles.isUntouched(file.replacingOccurrences(of: "\n", with: "\r\n")))
}
