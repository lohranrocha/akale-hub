import Foundation
import StarHubCore
import Testing

/// Um projeto e, fora dele, um arquivo que não pode vazar.
private func projectNextToASecret() throws -> (root: URL, project: URL, secret: URL) {
    let root = FileManager.default.temporaryDirectory.appending(path: "starhub-\(UUID().uuidString)", directoryHint: .isDirectory)
    let project = root.appending(path: "projeto", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: project.appending(path: "hub"), withIntermediateDirectories: true)
    let secret = root.appending(path: "chave-privada")
    try Data("SEGREDO\n".utf8).write(to: secret)
    return (root, project, secret)
}

@Test func contextoQueApontaParaForaNaoELido() throws {
    let (root, project, secret) = try projectNextToASecret()
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createSymbolicLink(at: project.appending(path: "hub/contexto.md"), withDestinationURL: secret)

    #expect(ProjectContext.read(project) == nil)
    #expect(ProjectFiles.read("hub/contexto.md", in: project) == nil)
}

@Test func pastaHubQueApontaParaForaNaoRecebeEscrita() throws {
    let (root, project, _) = try projectNextToASecret()
    defer { try? FileManager.default.removeItem(at: root) }
    let outside = root.appending(path: "fora", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: false)
    try Data("# Outro\n".utf8).write(to: outside.appending(path: "contexto.md"))
    try FileManager.default.removeItem(at: project.appending(path: "hub"))
    try FileManager.default.createSymbolicLink(at: project.appending(path: "hub"), withDestinationURL: outside)

    #expect(throws: ContextSaveError.self) { try ProjectContext.save("# Novo\n", original: "# Outro\n", in: project) }
    #expect(try String(contentsOf: outside.appending(path: "contexto.md"), encoding: .utf8) == "# Outro\n")
}

@Test func atalhoDentroDoProjetoContinuaValendo() throws {
    let (root, project, _) = try projectNextToASecret()
    defer { try? FileManager.default.removeItem(at: root) }
    try Data("# Dentro\n".utf8).write(to: project.appending(path: "NOTAS.md"))
    try FileManager.default.createSymbolicLink(
        at: project.appending(path: "hub/contexto.md"), withDestinationURL: project.appending(path: "NOTAS.md"))

    #expect(ProjectContext.read(project) == "# Dentro\n")
}

@Test func arquivoGiganteNaoELidoParaATela() throws {
    let (root, project, _) = try projectNextToASecret()
    defer { try? FileManager.default.removeItem(at: root) }
    try Data(count: 3_000_000).write(to: project.appending(path: "hub/backlog.md"))

    #expect(ProjectFiles.read("hub/backlog.md", in: project) == nil)
}

@Test(arguments: [
    (SessionState(running: 0, sessions: 0, unsavedText: false, pendingWork: false), false, QuitPlan.now),
    (SessionState(running: 2, sessions: 2, unsavedText: false, pendingWork: false), false, .cleanUp(askUnsaved: false, askRunning: 2)),
    (SessionState(running: 0, sessions: 1, unsavedText: false, pendingWork: false), false, .cleanUp(askUnsaved: false, askRunning: 0)),
    (SessionState(running: 1, sessions: 1, unsavedText: true, pendingWork: false), false, .cleanUp(askUnsaved: true, askRunning: 1)),
    (SessionState(running: 0, sessions: 0, unsavedText: false, pendingWork: true), false, .cleanUp(askUnsaved: false, askRunning: 0)),
    // Desligando o Mac, não se pergunta nada, mas se limpa.
    (SessionState(running: 3, sessions: 3, unsavedText: true, pendingWork: false), true, .cleanUp(askUnsaved: false, askRunning: 0)),
])
func oQueAcontecaAoSair(state: SessionState, systemIsQuitting: Bool, expected: QuitPlan) {
    #expect(QuitPlan.decide(state, systemIsQuitting: systemIsQuitting) == expected)
}
