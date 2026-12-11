import Foundation
import StarHubCore
import Testing

private let home = URL(filePath: "/Users/teste", directoryHint: .isDirectory)

private func temporaryFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "starhub-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@Test func raizSegueAOrdemDePrioridade() {
    let both = RootLocation.resolve(environment: ["STARHUB_ROOT": "~/Dev"], preference: "/x/y", home: home)
    #expect(both.source == .environment)
    #expect(both.url.path(percentEncoded: false) == "/Users/teste/Dev/")

    #expect(RootLocation.resolve(environment: [:], preference: "/x/y", home: home).source == .preferences)

    let standard = RootLocation.resolve(environment: ["STARHUB_ROOT": "relativo"], preference: "", home: home)
    #expect(standard.source == .standard)
    #expect(standard.url.path(percentEncoded: false) == "/Users/teste/AkaleHub/")
}

@Test(arguments: [
    "Library/Mobile Documents/com~apple~CloudDocs/StarHub", "Library/CloudStorage/GoogleDrive-x/StarHub",
    "Dropbox/StarHub", "OneDrive/StarHub", "Desktop/StarHub", "documents/StarHub", "Documents",
])
func detectaPastaSincronizada(path: String) {
    #expect(SyncedFolder.service(containing: home.appending(path: path), home: home) != nil)
}

@Test(arguments: ["StarHub", "DocumentsAntigos/StarHub", "dev/Dropbox"])
func naoAcusaPastaComum(path: String) {
    #expect(SyncedFolder.service(containing: home.appending(path: path), home: home) == nil)
}

@Test func detectaAtalhoParaPastaSincronizada() throws {
    let home = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: home) }
    let documents = home.appending(path: "Documents")
    try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: false)
    let link = home.appending(path: "atalho")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: documents)

    // A subpasta ainda não existe, como na primeira execução.
    #expect(SyncedFolder.service(containing: link.appending(path: "StarHub"), home: home) != nil)
}

@Test func criaOConfigPadraoERele() throws {
    let root = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: root) }

    #expect(try HubConfig.load(root: root) == HubConfig())
    #expect(FileManager.default.fileExists(atPath: HubConfig.fileURL(in: root).path(percentEncoded: false)))
    #expect(try HubConfig.load(root: root) == HubConfig())
}

@Test func arquivoParcialCompletaComOPadrao() throws {
    let root = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    _ = try HubConfig.load(root: root)
    try Data(#"{"terminal": {"maxSessions": 3}}"#.utf8).write(to: HubConfig.fileURL(in: root))

    let config = try HubConfig.load(root: root)
    #expect(config.terminal.maxSessions == 3)
    #expect(config.terminal.scrollbackLines == 5000)
    #expect(config[.gemini].model == "gemini-4-neon-high")
}

@Test(arguments: [
    (#"{"gemini": {"model": "claude-x"}}"#, "gemini.model"),
    (#"{"terminal": {"maxSessions": "muitas"}}"#, "terminal.maxSessions"),
    (#"{"terminal": {"scrollbackLines": 1}}"#, "terminal.scrollbackLines"),
    ("isto não é JSON", "JSON"),
])
func arquivoInvalidoDizOCampoENaoESobrescrito(content: String, expected: String) throws {
    let root = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    _ = try HubConfig.load(root: root)
    try Data(content.utf8).write(to: HubConfig.fileURL(in: root))

    let error = #expect(throws: ConfigError.self) { try HubConfig.load(root: root) }
    #expect(error?.message.contains(expected) == true)
    #expect(try String(contentsOf: HubConfig.fileURL(in: root), encoding: .utf8) == content)
}

@Test func quemTinhaAPastaAntigaContinuaNela() throws {
    let home = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: home) }
    func chosen() -> String { RootLocation.resolve(environment: [:], preference: nil, home: home).url.lastPathComponent }

    #expect(chosen() == "AkaleHub")
    try FileManager.default.createDirectory(at: home.appending(path: "StarHub"), withIntermediateDirectories: false)
    #expect(chosen() == "StarHub")
    try FileManager.default.createDirectory(at: home.appending(path: "AkaleHub"), withIntermediateDirectories: false)
    #expect(chosen() == "AkaleHub")
}
