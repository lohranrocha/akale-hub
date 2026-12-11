import AppKit
import StarHubCore
import Testing

@testable import StarHubUI

/// Um modelo com um projeto criado.
@MainActor
private func ready(config: String? = nil) async throws -> (Sandbox, AppModel, ProjectSummary) {
    let sandbox = try Sandbox()
    if let config {
        let folder = sandbox.folder.appending(path: "raiz/config", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(config.utf8).write(to: folder.appending(path: "config.json"))
    }
    let model = await sandbox.model()
    try await model.createProject(name: "Um", slug: "um", remote: "")
    return (sandbox, model, try #require(model.project))
}

@MainActor
private func finish(_ sandbox: Sandbox, _ model: AppModel) async {
    await model.store.terminateAll()
    sandbox.remove()
}

@MainActor
@Test func umaSessaoPorProjetoETipo() async throws {
    let (sandbox, model, project) = try await ready()
    model.open(.claude, in: project, resume: false)
    let first = try #require(model.store.sessions.first)
    model.open(.claude, in: project, resume: true)

    #expect(model.store.sessions.count == 1)
    #expect(model.store.sessions.first === first)
    #expect(model.selectedKind == .ai(.claude))
    await finish(sandbox, model)
}

@MainActor
@Test func limiteDeSessoesAvisaEmVezDeAbrir() async throws {
    let (sandbox, model, project) = try await ready(config: #"{"terminal": {"maxSessions": 1}}"#)
    model.open(.claude, in: project, resume: false)
    model.open(.codex, in: project, resume: false)

    #expect(model.store.sessions.count == 1)
    #expect(model.sessionError?.contains("1 sessões") == true)
    await finish(sandbox, model)
}

@MainActor
@Test func abasTelaDivididaEFechamento() async throws {
    let (sandbox, model, project) = try await ready()
    model.toggleSplit()
    #expect(model.splitSession == nil)

    model.open(.claude, in: project, resume: false)
    model.open(.codex, in: project, resume: false)
    model.selectTab(0)
    #expect(model.selectedKind == nil)
    model.selectTab(2)
    #expect(model.selectedKind == .ai(.codex))
    model.selectTab(9)
    #expect(model.selectedKind == .ai(.codex))

    model.toggleSplit()
    #expect(model.splitSession?.id.kind == .ai(.claude))

    // Rodando, fechar pede confirmação; nada é encerrado ainda.
    let codex = try #require(model.store.session(.init(project: project.url, kind: .ai(.codex))))
    model.requestClose(codex)
    #expect(model.closing == codex.id)
    #expect(codex.isRunning)

    await model.close(codex.id)
    #expect(model.selectedKind == nil)
    #expect(model.splitSession == nil)
    #expect(model.store.sessions.count == 1)
    await finish(sandbox, model)
}

@MainActor
@Test func sessaoEncerradaEhSubstituida() async throws {
    let (sandbox, model, project) = try await ready()
    model.openShell(in: project)
    let first = try #require(model.store.sessions.first)
    first.view.send(data: ArraySlice(Array("exit\r".utf8)))
    for _ in 0..<100 where first.isRunning { try await Task.sleep(for: .milliseconds(100)) }
    #expect(!first.isRunning)
    #expect(model.sessionState.running == 0)
    #expect(model.sessionState.sessions == 1)

    model.openShell(in: project)
    #expect(model.store.sessions.count == 1)
    #expect(model.store.sessions.first !== first)
    #expect(model.store.sessions.first?.isRunning == true)
    await finish(sandbox, model)
}

@MainActor
@Test func rascunhoNaoSePerdeNemEhSobrescrito() async throws {
    let (sandbox, model, project) = try await ready()
    model.loadDraft(project)
    model.drafts[project.url]?.text += "meu texto"
    let typed = model.drafts[project.url]?.text

    // Uma IA muda o arquivo enquanto o usuário digita; o app acompanha sem apagar o digitado.
    let file = project.url.appending(path: "hub/contexto.md")
    try Data("# Mudado por fora\n".utf8).write(to: file)
    model.selectedProject = nil
    model.selectedProject = project.id
    await model.refresh()
    #expect(model.drafts[project.url]?.text == typed)
    #expect(model.sessionState.unsavedText)

    #expect(throws: ContextSaveError.conflict) { try model.saveDraft(project, overwriteEdited: false) }
    #expect(try String(contentsOf: file, encoding: .utf8) == "# Mudado por fora\n")

    model.loadDraft(project, discarding: true)
    #expect(model.drafts[project.url]?.text == "# Mudado por fora\n")
    #expect(!model.hasUnsavedDrafts)
    await finish(sandbox, model)
}

@MainActor
@Test func quadroAcompanhaOArquivo() async throws {
    let (sandbox, model, project) = try await ready()
    let table = "| ID | Tarefa | Status |\n|---|---|---|\n| 1 | Nova | feita |\n"
    try Data(table.utf8).write(to: project.url.appending(path: "hub/backlog.md"))
    model.readHub()
    #expect(model.tasks.map(\.title) == ["Nova"])
    await finish(sandbox, model)
}

@MainActor
@Test func configInvalidoAvisaEMantemOArquivo() async throws {
    let (sandbox, model, _) = try await ready(config: "{ quebrado")
    #expect(model.warnings.contains { $0.contains("config.json") })
    // Os padrões valem; a escolha das IAs fica só na memória, sem tocar no arquivo quebrado.
    #expect(model.config.terminal == HubConfig().terminal)
    let file = sandbox.folder.appending(path: "raiz/config/config.json")
    #expect(try String(contentsOf: file, encoding: .utf8) == "{ quebrado")
    await finish(sandbox, model)
}

@MainActor
@Test func salvarPeloAppContaComoTrabalhoPendente() async throws {
    let (sandbox, model, project) = try await ready()
    let result = try await model.saveSession(project, message: "x", approved: [])
    #expect(result.push == .noRemote)
    #expect(model.pendingWork == 0)
    await finish(sandbox, model)
}

@MainActor
@Test(arguments: [(ProviderID.claude, "--continue"), (.codex, "resume --last"), (.gemini, "--continue")])
func continuarUltimaConversaChegaNaCLI(id: ProviderID, expected: String) async throws {
    let (sandbox, model, project) = try await ready()
    model.open(id, in: project, resume: true)
    let session = try #require(model.store.sessions.first)
    var text = ""
    for _ in 0..<100 where !text.contains("]") {
        try await Task.sleep(for: .milliseconds(100))
        session.view.selectAll(nil)
        // A linha pode quebrar na largura do terminal.
        text = (session.view.getSelection() ?? "").replacingOccurrences(of: "\n", with: "")
    }
    #expect(text.contains(expected), "\(text)")
    await finish(sandbox, model)
}

@MainActor
@Test(arguments: ProviderID.allCases)
func tarefaChegaNaIAAoComecarEDepoisEhColada(id: ProviderID) async throws {
    let (sandbox, model, project) = try await ready()
    let table = "| ID | Tarefa | IA | Status |\n|-|-|-|-|\n| T7 | Implementar o login | | a fazer |\n"
    try Data(table.utf8).write(to: project.url.appending(path: "hub/backlog.md"))
    model.readHub()
    let task = try #require(model.tasks.first)
    // O modelo de projeto novo manda implementação para o Codex.
    #expect(model.suggestion(for: task).provider == .codex)

    model.start(Assignment.briefing(for: task), with: id, in: project)
    let session = try #require(model.store.sessions.first)
    #expect(model.selectedKind == .ai(id))

    func screen() -> String {
        session.view.selectAll(nil)
        return (session.view.getSelection() ?? "").replacingOccurrences(of: "\n", with: "")
    }
    for _ in 0..<100 where !screen().contains("Tarefa T7") { try await Task.sleep(for: .milliseconds(100)) }
    #expect(screen().contains("Tarefa T7: Implementar o login"), "\(screen())")

    // Com a sessão rodando, não abre outra: cola.
    model.start("segunda mensagem", with: id, in: project)
    session.view.send(data: ArraySlice(Array("\r".utf8)))
    for _ in 0..<100 where !screen().contains("segunda mensagem") { try await Task.sleep(for: .milliseconds(100)) }
    #expect(screen().contains("segunda mensagem"), "\(screen())")
    #expect(model.store.sessions.count == 1)
    await finish(sandbox, model)
}

@MainActor
@Test func planoDoGerenteDoProjetoNovoAteOQuadro() async throws {
    let (sandbox, model, project) = try await ready()
    model.readHub()
    #expect(model.needsPlan)
    #expect(!model.contextOutOfDate)

    model.start(Assignment.planningPrompt, with: .claude, in: project)
    let session = try #require(model.store.sessions.first)
    func screen() -> String {
        session.view.selectAll(nil)
        return (session.view.getSelection() ?? "").replacingOccurrences(of: "\n", with: "")
    }
    for _ in 0..<100 where !screen().contains("gerente deste projeto") { try await Task.sleep(for: .milliseconds(100)) }
    #expect(screen().contains("Você é o gerente deste projeto"), "\(screen())")

    // O que a IA faria depois da entrevista.
    try Data("# Loja\n\n## Objetivo\nVender café.\n".utf8).write(to: project.url.appending(path: "hub/contexto.md"))
    try Data("| ID | Tarefa | IA | Status |\n|-|-|-|-|\n| 1 | Catálogo | Codex | a fazer |\n".utf8)
        .write(to: project.url.appending(path: "hub/backlog.md"))
    model.readHub()

    #expect(!model.needsPlan)
    #expect(model.tasks.map(\.title) == ["Catálogo"])
    #expect(model.project?.name == "Loja")
    #expect(model.contextOutOfDate)

    model.updateGenerated()
    #expect(!model.contextOutOfDate)
    #expect(try String(contentsOf: project.url.appending(path: "CLAUDE.md"), encoding: .utf8).contains("Vender café."))
    await finish(sandbox, model)
}

@MainActor
@Test func atualizarNaoApagaGeradoEditadoSemPerguntar() async throws {
    let (sandbox, model, project) = try await ready()
    let claude = project.url.appending(path: "CLAUDE.md")
    try Data("memória que a IA anotou\n".utf8).write(to: claude)
    model.readHub()
    #expect(model.contextOutOfDate)

    model.updateGenerated()
    #expect(model.editedGenerated.map(\.name) == ["CLAUDE.md"])
    #expect(try String(contentsOf: claude, encoding: .utf8) == "memória que a IA anotou\n")

    model.updateGenerated(overwriteEdited: true)
    #expect(try String(contentsOf: claude, encoding: .utf8).contains("sha256:"))
    await finish(sandbox, model)
}

@MainActor
@Test(arguments: [(ProviderID.claude, "--permission-mode plan"), (.codex, "--sandbox read-only"), (.gemini, "--mode plan")])
func segundaOpiniaoAbreEmModoDeLeitura(id: ProviderID, flags: String) async throws {
    let (sandbox, model, project) = try await ready()
    model.review("Segunda opinião sobre a T1", with: id, in: project)
    let session = try #require(model.store.sessions.first)
    func screen() -> String {
        session.view.selectAll(nil)
        return (session.view.getSelection() ?? "").replacingOccurrences(of: "\n", with: "")
    }
    for _ in 0..<100 where !screen().contains("T1") { try await Task.sleep(for: .milliseconds(100)) }
    #expect(screen().contains(flags), "\(screen())")

    // Com a sessão aberta não se manda outra revisão: o modo dela já está decidido.
    model.review("outra", with: id, in: project)
    #expect(model.sessionError?.contains("modo de leitura") == true)
    #expect(model.store.sessions.count == 1)
    await finish(sandbox, model)
}

@MainActor
@Test func macPreparadoNaoAbreOsPrimeirosPassos() async throws {
    let (sandbox, model, _) = try await ready()
    #expect(model.setupChecks.contains { $0.id == .gitIdentity && $0.state == .ready })
    #expect(!model.showingSetup)
    await finish(sandbox, model)
}

@MainActor
@Test func semConexaoNadaEhConsultadoNemAberto() async throws {
    let sandbox = try Sandbox()
    let model = await sandbox.model(connecting: false)
    try await model.createProject(name: "Um", slug: "um", remote: "")
    let project = try #require(model.project)

    #expect(model.installedProviders == [])
    #expect(model.usage.isEmpty)
    model.open(.claude, in: project, resume: false)
    model.start("tarefa", with: .codex, in: project)
    model.review("revisar", with: .gemini, in: project)
    #expect(model.store.sessions.isEmpty)
    #expect(model.sessionError?.contains("Provedores") == true)

    await model.connect(.claude)
    #expect(model.installedProviders == [.claude])
    #expect(model.usage.keys.sorted { $0.rawValue < $1.rawValue } == [.claude])
    // A escolha fica gravada para a próxima vez.
    #expect(try HubConfig.load(root: model.root.url).connected == [.claude])

    model.disconnect(.claude)
    #expect(model.installedProviders == [])
    #expect(model.usage.isEmpty)
    await finish(sandbox, model)
}

@MainActor
@Test func entrarNaContaAbreOLoginDaCLIEConecta() async throws {
    let sandbox = try Sandbox()
    let model = await sandbox.model(connecting: false)
    model.startLogin(.codex)
    let login = try #require(model.login)
    func screen() -> String {
        login.session.view.selectAll(nil)
        return login.session.view.getSelection() ?? ""
    }
    // A CLI falsa sai em silêncio no login; o terminal só precisa ter rodado e encerrado.
    for _ in 0..<50 where login.session.isRunning { try await Task.sleep(for: .milliseconds(100)) }
    #expect(!login.session.isRunning, "\(screen())")
    #expect(model.store.sessions.isEmpty)

    await model.finishLogin()
    #expect(model.login == nil)
    #expect(model.isConnected(.codex))
    await finish(sandbox, model)
}

@MainActor
@Test func loginAbandonadoNaoConecta() async throws {
    let sandbox = try Sandbox()
    let codex = sandbox.folder.appending(path: "bin/codex")
    try Data("#!/bin/sh\ncase \"$1 $2\" in '--version ') echo 9.9.9 ;; 'login status') echo 'Not logged in' ;; esac\n".utf8)
        .write(to: codex)
    let model = await sandbox.model(connecting: false)
    model.startLogin(.codex)
    await model.finishLogin()

    #expect(!model.isConnected(.codex))
    await finish(sandbox, model)
}

@MainActor
@Test func semConexaoNaoSePerguntaPelaConta() async throws {
    let sandbox = try Sandbox()
    let log = sandbox.folder.appending(path: "chamadas")
    for name in ["claude", "codex"] {
        let script = "#!/bin/sh\necho \"\(name) $*\" >> '\(log.path(percentEncoded: false))'\necho 9.9.9\n"
        try Data(script.utf8).write(to: sandbox.folder.appending(path: "bin/\(name)"))
    }
    let model = await sandbox.model(connecting: false)

    let calls = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
    #expect(!calls.isEmpty)
    #expect(calls.split(separator: "\n").allSatisfy { $0.hasSuffix("--version") }, "\(calls)")
    await finish(sandbox, model)
}

@MainActor
@Test func conectarDuranteOutraConsultaNaoPerdeOUso() async throws {
    let sandbox = try Sandbox()
    let model = await sandbox.model(connecting: false)
    async let first: Void = model.connect(.claude)
    async let second: Void = model.connect(.codex)
    async let third: Void = model.connect(.gemini)
    _ = await (first, second, third)

    #expect(model.usage.count == 3)
    await finish(sandbox, model)
}

@MainActor
@Test func tarefaNaoEhColadaEmRevisaoNemEmQuemNaoEstaPronto() async throws {
    let (sandbox, model, project) = try await ready()
    model.review("revisar", with: .claude, in: project)
    model.start("plano", with: .claude, in: project)
    #expect(model.sessionError?.contains("só de leitura") == true)

    // Uma CLI que não avisou que aceita colagem: o texto vai para a área de transferência.
    try Data("#!/bin/sh\necho pergunta; read x; echo \"respondeu: $x\"; sleep 30\n".utf8)
        .write(to: sandbox.folder.appending(path: "bin/codex"))
    model.open(.codex, in: project, resume: false)
    let session = try #require(model.store.session(.init(project: project.url, kind: .ai(.codex))))
    try await Task.sleep(for: .milliseconds(800))
    model.start("linha um\nlinha dois", with: .codex, in: project)
    try await Task.sleep(for: .milliseconds(500))
    session.view.selectAll(nil)
    #expect(model.sessionError?.contains("copiado") == true)
    #expect(!(session.view.getSelection() ?? "").contains("respondeu"))
    await finish(sandbox, model)
}

@MainActor
@Test func excluirProjetoEncerraAsSessoesEVaiParaALixeira() async throws {
    let (sandbox, model, project) = try await ready()
    model.open(.claude, in: project, resume: false)
    model.loadDraft(project)
    model.drafts[project.url]?.text += "não salvo"
    let pid = try #require(model.store.sessions.first).view.process.shellPid

    await model.deleteProject(project)

    #expect(model.sessionError == nil)
    #expect(model.projects.isEmpty)
    #expect(model.selectedProject == nil)
    #expect(model.store.sessions.isEmpty)
    #expect(!model.hasUnsavedDrafts)
    // O sistema dá baixa no processo logo depois.
    for _ in 0..<50 where kill(pid, 0) == 0 { try await Task.sleep(for: .milliseconds(100)) }
    #expect(kill(pid, 0) != 0)
    // Foi para a "lixeira", inteiro: nada é apagado.
    let trashed = sandbox.folder.appending(path: "lixeira/um/hub/contexto.md")
    #expect(FileManager.default.fileExists(atPath: trashed.path(percentEncoded: false)))
    sandbox.remove()
}
