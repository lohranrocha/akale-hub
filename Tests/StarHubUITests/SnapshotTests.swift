import AppKit
import StarHubCore
import SwiftUI
import Testing

@testable import StarHubUI

/// Imagens das telas, para comparar com o protótipo:
/// `STARHUB_SNAPSHOTS=/pasta swift test --filter imagensDasTelas`
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["STARHUB_SNAPSHOTS"] != nil))
func imagensDasTelas() async throws {
    let output = URL(filePath: ProcessInfo.processInfo.environment["STARHUB_SNAPSHOTS"]!, directoryHint: .isDirectory)
    let sandbox = try Sandbox()
    defer { sandbox.remove() }
    let model = await sandbox.model()

    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 1440, height: 900), styleMask: [.titled, .fullSizeContentView],
        backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: .darkAqua)
    // Fora do .app o ícone seria o genérico.
    let icon = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../scripts/AppIcon.icns")
    NSApplication.shared.applicationIconImage = NSImage(contentsOf: icon.standardizedFileURL)
    let host = NSHostingView(rootView: ContentView(model: model).frame(width: 1440, height: 900))
    window.contentView = host

    func shoot(_ name: String) async throws {
        try await Task.sleep(for: .milliseconds(900))
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])?.write(to: output.appending(path: "\(name).png"))
    }

    try await shoot("0-vazio")
    try await model.createProject(name: "Akale Hub", slug: "starhub", remote: "")
    try await model.createProject(name: "financas-pessoais", slug: "financas-pessoais", remote: "")
    model.selectedProject = "starhub"
    let project = try #require(model.project)
    let backlog = """
        ## Fase 1

        | ID | Tarefa | IA | Motivo | Aceite | Status |
        | --- | --- | --- | --- | --- | --- |
        | F1-01 | Criar repositório privado no GitHub | Você | conta | feito | feita |
        | F1-02 | Definir arquitetura da Fase 1 | Claude | desenho | aprovada | feita |
        | F1-03 | Pesquisar Windows (WSL2 vs nativo) | Gemini | pesquisa | documento | feita |
        | F1-09 | Terminal embutido nas pastas dos projetos | Claude | código | abre | em andamento |
        | F1-10 | Gerador de contexto | Codex | código | teste | revisão |
        | F1-11 | Salvar sessão: commit e push | Claude | código | no GitHub | a fazer |
        | F1-17 | Telas conforme o protótipo | Claude | código | aprovado | a fazer |
        """
    try Data(backlog.utf8).write(to: project.url.appending(path: "hub/backlog.md"))
    await model.refresh()
    try await shoot("1-quadro")

    model.open(.claude, in: project, resume: false)
    model.open(.codex, in: project, resume: false)
    model.select(.ai(.claude))
    try await shoot("2-terminal")
    model.toggleSplit()
    try await shoot("3-dividida")
    model.toggleSplit()
    model.showingPanel = false
    model.select(nil)
    try await shoot("4-foco")
    model.selectedProject = nil
    try await shoot("5-projetos")
    model.showingProviders = true
    model.disconnect(.codex)
    try await shoot("5b-provedores")
    model.showingProviders = false
    await model.connect(.codex)

    // O painel formatado, com o próprio README como amostra.
    let readme = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../README.md").standardizedFileURL
    for file in ["contexto", "backlog", "decisoes"] {
        try FileManager.default.removeItem(at: project.url.appending(path: "hub/\(file).md"))
        try FileManager.default.copyItem(at: readme, to: project.url.appending(path: "hub/\(file).md"))
    }
    model.selectedProject = "starhub"
    model.showingPanel = true
    await model.refresh()
    for (index, section) in PanelSection.allCases.enumerated() {
        model.panelSection = section
        try await shoot("\(6 + index)-\(section.rawValue)")
    }
    await model.store.terminateAll()

    // Primeiros passos num Mac sem identidade no git, sem gh e só com o Claude.
    let bare = URL(filePath: sandbox.folder.path(percentEncoded: false)).appending(path: "gitconfig-vazio")
    let environment = sandbox.environment.merging(
        ["GIT_CONFIG_GLOBAL": bare.path(percentEncoded: false), "PATH": "/usr/bin:/bin"]) { _, new in new }
    let other = AppModel(processEnvironment: environment) { ShellEnvironment(variables: environment, warning: nil) }
    await other.detectCLIs()
    let sheet = NSHostingView(rootView: SetupSheet(model: other).environment(\.colorScheme, .dark))
    sheet.frame = NSRect(x: 0, y: 0, width: 600, height: 620)
    window.setContentSize(sheet.frame.size)
    window.contentView = sheet
    try await Task.sleep(for: .milliseconds(900))
    sheet.layoutSubtreeIfNeeded()
    let bitmap = try #require(sheet.bitmapImageRepForCachingDisplay(in: sheet.bounds))
    sheet.cacheDisplay(in: sheet.bounds, to: bitmap)
    try bitmap.representation(using: .png, properties: [:])?.write(to: output.appending(path: "9-primeiros-passos.png"))
}
