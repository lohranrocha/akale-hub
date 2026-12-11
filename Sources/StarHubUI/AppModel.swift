import Foundation
import Observation
import AppKit
import StarHubCore
import SwiftTerm

@MainActor @Observable
package final class AppModel {
    private(set) var root: RootLocation
    private(set) var config = HubConfig()
    private(set) var warnings: [String] = []
    private(set) var projects: [ProjectSummary] = []
    var selectedProject: ProjectSummary.ID? {
        didSet {
            guard selectedProject != oldValue else { return }
            git = nil
            showingProviders = false
            readHub()
            Task { await refreshGit() }
        }
    }
    package var showingNewProject = false
    private(set) var clis: [ProviderID: DetectResult] = [:]
    private(set) var usage: [ProviderID: Result<Usage, UsageReader.Unavailable>] = [:]
    private(set) var usageReadAt: Date?
    private var usageTask: Task<Void, Never>?
    private var detectionTask: Task<Void, Never>?
    /// Muda a cada nova detecção, conexão ou desconexão: resultado antigo é descartado.
    private var generation: [ProviderID: Int] = [:]
    /// Projetos com uma operação de git em andamento.
    private var busyProjects: Set<URL> = []
    package var showingProviders = false
    /// O login em andamento, num terminal próprio.
    var login: (id: ProviderID, session: TerminalSession)?
    /// A tela de provedores se oferece uma vez por execução a quem não conectou nada.
    private var offeredProviders = false
    private var shell: Task<ShellEnvironment, Never>?
    private var environment: [String: String]?
    let store = SessionStore()
    /// Aba escolhida em cada projeto; sem entrada, a visão geral.
    /// Sessão escolhida em cada projeto; sem entrada, o Quadro.
    private var tab: [URL: SessionKind] = [:]
    private var split: Set<URL> = []
    package var showingPanel = true
    var panelSection = PanelSection.context
    package var showingNewSession = false
    package var showingSave = false
    var closing: TerminalSession.ID?
    private(set) var git: SessionSaver.Summary?
    private(set) var tasks: [BacklogTask] = []
    private(set) var needsPlan = false
    private(set) var contextOutOfDate = false
    var showingPlan = false
    package var showingSetup = false
    private(set) var setupChecks: [SetupCheck] = []
    /// A janela de primeiros passos abre sozinha uma vez por execução, e só se faltar o essencial.
    private var offeredSetup = false
    var showingClosePhase = false
    /// Gerados editados à mão que a atualização apagaria.
    var editedGenerated: [EditedFile] = []
    private(set) var backlogText: String?
    private(set) var decisionsText: String?
    var drafts: [URL: ContextDraft] = [:]
    var sessionError: String?
    /// Envios ao GitHub em andamento; sair espera por eles.
    private(set) var pendingWork = 0

    private let home = FileManager.default.homeDirectoryForCurrentUser
    private let processEnvironment: [String: String]
    private let trash: @Sendable (URL) throws -> Void
    /// Projeto que a pessoa pediu para excluir, aguardando confirmação.
    var deleting: ProjectSummary?
    private let loadShell: @Sendable () async -> ShellEnvironment

    /// Os parâmetros existem para os testes apontarem para uma pasta e um shell próprios.
    package init(
        processEnvironment: [String: String] = ProcessInfo.processInfo.environment,
        loadShell: @escaping @Sendable () async -> ShellEnvironment = { await ShellEnvironment.load() },
        trash: @escaping @Sendable (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    ) {
        self.processEnvironment = processEnvironment
        self.loadShell = loadShell
        self.trash = trash
        root = Self.resolveRoot(environment: processEnvironment, home: home)
        reload()
        Task { await detectCLIs() }
    }

    /// `nil` volta para a pasta padrão.
    func chooseRoot(_ url: URL?) {
        UserDefaults.standard.set(url?.path(percentEncoded: false), forKey: RootLocation.preferencesKey)
        root = Self.resolveRoot(environment: processEnvironment, home: home)
        reload()
        Task { await detectCLIs() }
    }

    func detectCLIs() async {
        // Uma verificação completa por vez: cruzadas, uma descartava os resultados da outra.
        while let running = detectionTask { await running.value }
        let task = Task {
            await runDetection()
            detectionTask = nil
        }
        detectionTask = task
        await task.value
    }

    private func runDetection() async {
        // O ambiente do shell é lido uma vez e reaproveitado, inclusive pelo git.
        let loading = shell ?? Task { [loadShell] in await loadShell() }
        shell = loading
        let loaded = await loading.value
        environment = loaded.variables
        if let warning = loaded.warning, !warnings.contains(warning) { warnings.append(warning) }

        let providers = ProviderID.allCases.map { CLIProvider(id: $0, config: config, environment: loaded.variables) }
        await withTaskGroup(of: (ProviderID, Int, DetectResult).self) { group in
            for provider in providers {
                let connected = isConnected(provider.id)
                let ticket = renew(provider.id)
                group.addTask { (provider.id, ticket, await provider.detect(checkingLogin: connected)) }
            }
            for await (id, ticket, result) in group where generation[id] == ticket { clis[id] = result }
        }
        await checkSetup()
        if !offeredProviders, config.connected.isEmpty { showingProviders = true }
        offeredProviders = true
        await refreshUsage()
    }

    // MARK: Provedores

    func isConnected(_ id: ProviderID) -> Bool { config.connected.contains(id) }

    func connect(_ id: ProviderID) async {
        guard !isConnected(id) else { return }
        setConnected(config.connected + [id])
        await readAccount(id)
        await refreshUsage()
    }

    /// Instalação e conta de uma IA.
    private func readAccount(_ id: ProviderID) async {
        guard let environment else { return }
        let provider = CLIProvider(id: id, config: config, environment: environment)
        let ticket = renew(id)
        let result = await provider.detect(checkingLogin: true)
        if generation[id] == ticket { clis[id] = result }
    }

    private func renew(_ id: ProviderID) -> Int {
        let next = (generation[id] ?? 0) + 1
        generation[id] = next
        return next
    }

    /// Só no app: a conta continua conectada na própria CLI.
    func disconnect(_ id: ProviderID) {
        setConnected(config.connected.filter { $0 != id })
        _ = renew(id)
        usage[id] = nil
    }

    private func setConnected(_ ids: [ProviderID]) {
        config.connected = ids
        do {
            try config.save(root: root.url)
        } catch {
            sessionError = "\(error.message) A escolha vale só até fechar o app."
        }
    }

    func startLogin(_ id: ProviderID) {
        // Um login por vez: o segundo pedido deixaria o primeiro terminal solto.
        guard let environment, login == nil else { return }
        let provider = CLIProvider(id: id, config: config, environment: environment)
        do {
            let session = TerminalSession(
                id: .init(project: home, kind: .ai(id)), projectName: "login",
                launch: try provider.loginLaunch(in: home), scrollbackLines: 1000)
            login = (id, session)
        } catch {
            sessionError = error.localizedDescription
        }
    }

    /// Fecha o terminal de login e conecta só com um sinal de que a pessoa entrou.
    func finishLogin() async {
        guard let login, let environment else { return }
        self.login = nil
        await login.session.terminate()
        await readAccount(login.id)
        guard case .installed(let installation) = clis[login.id] else { return }
        var entered = installation.account.loggedIn == true
        // O `agy` não informa o login: só vale se ele responder o limite.
        if login.id == .gemini {
            let result = await UsageReader.read(login.id, executable: installation.executable, environment: environment)
            entered = (try? result.get()) != nil
        }
        guard entered else { return }
        if isConnected(login.id) { await refreshUsage() } else { await connect(login.id) }
    }

    /// Chaves de API presentes para uma IA (só os nomes).
    func billingKeys(for id: ProviderID) -> [String] {
        environment.map { ShellEnvironment.billingKeys(for: id, in: $0) } ?? []
    }

    var billingWarning: String? {
        let found = ProviderID.allCases.flatMap { billingKeys(for: $0) }
        guard !found.isEmpty else { return nil }
        return "Há chave de API neste Mac (\(found.joined(separator: ", "))). A IA pode usá-la e cobrar por uso, fora da assinatura. Para evitar, apague a variável do perfil do seu terminal e reabra o app."
    }

    func checkSetup() async {
        guard let environment else { return }
        setupChecks = await Setup(environment: environment).checks(clis: clis)
        // Só decide se abre sozinho quando já sabe das três.
        guard clis.count == ProviderID.allCases.count else { return }
        if !offeredSetup, Setup.isBlocked(setupChecks) { showingSetup = true }
        offeredSetup = true
    }

    func setGitIdentity(name: String, email: String) async throws {
        guard let environment else { return }
        try await Setup(environment: environment).setIdentity(name: name, email: email)
        await checkSetup()
    }

    func saveSession(
        _ project: ProjectSummary, message: String, approved: Set<String>, destination: String? = nil
    ) async throws -> SessionSaver.Result {
        try await exclusively(project.url) {
            try await saver.save(project.url, message: message, approved: approved, destination: destination)
        }
    }

    private var removal: ProjectRemoval {
        ProjectRemoval(root: root.url, git: environment.map { Git(environment: $0) } ?? Git())
    }

    func atRisk(_ project: ProjectSummary) async -> [String] {
        await removal.atRisk(project)
    }

    /// Encerra as IAs do projeto e manda a pasta para a Lixeira.
    func deleteProject(_ project: ProjectSummary) async {
        do {
            try await exclusively(project.url) {
                for session in store.sessions(of: project.url) { await close(session.id) }
                try removal.remove(project.url, trash: trash)
                drafts[project.url] = nil
                tab[project.url] = nil
                split.remove(project.url)
            }
            if selectedProject == project.id { selectedProject = nil }
        } catch {
            sessionError = "Não foi possível excluir: \(error.localizedDescription)"
        }
        refreshProjects()
    }

    func setRemote(_ url: String, for project: ProjectSummary) async throws {
        try await exclusively(project.url) { try await saver.setRemote(url, in: project.url) }
    }

    /// Conta como trabalho pendente (⌘Q espera) e roda sozinha naquele projeto.
    private func exclusively<Value: Sendable>(
        _ project: URL, _ work: @MainActor () async throws -> Value
    ) async throws -> Value {
        pendingWork += 1
        defer { pendingWork -= 1 }
        while busyProjects.contains(project) { try await Task.sleep(for: .milliseconds(50)) }
        busyProjects.insert(project)
        defer { busyProjects.remove(project) }
        return try await work()
    }

    var saver: SessionSaver {
        SessionSaver(git: environment.map { Git(environment: $0) } ?? Git())
    }

    /// Consulta o limite de cada CLI instalada. Não gasta cota.
    func refreshUsage() async {
        // Uma consulta por vez, mas nenhum pedido é descartado: quem chega espera e consulta de novo.
        while let running = usageTask { await running.value }
        let task = Task {
            await readUsage()
            usageTask = nil
        }
        usageTask = task
        await task.value
    }

    private func readUsage() async {
        guard let environment else { return }
        let installed = clis.compactMap { id, result -> (ProviderID, URL)? in
            if isConnected(id), case .installed(let installation) = result { return (id, installation.executable) }
            return nil
        }
        let tickets = generation
        await withTaskGroup(of: (ProviderID, Result<Usage, UsageReader.Unavailable>).self) { group in
            for (id, executable) in installed {
                group.addTask {
                    (id, await UsageReader.read(id, executable: executable, environment: environment))
                }
            }
            for await (id, result) in group {
                // Pode ter sido desconectada durante a consulta.
                // Ou reconectada em outra conta: aí vale a consulta seguinte.
                guard isConnected(id), generation[id] == tickets[id] else { continue }
                usage[id] = result
                log(id, result)
            }
        }
        usageReadAt = .now
    }

    /// Anota cada leitura em `<rootDir>/logs/uso.log`, para conferir o que o app recebeu.
    private func log(_ id: ProviderID, _ result: Result<Usage, UsageReader.Unavailable>) {
        let reading = switch result {
        case .success(let usage): usage.windows.map { "\($0.label)=\($0.usedPercent)%" }.joined(separator: " ")
        case .failure(let problem): problem.message
        }
        let url = root.url.appending(path: "logs/uso.log")
        let line = Data("\(Date.now.ISO8601Format()) \(id.executableName) \(reading)\n".utf8)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Recomeça quando passa de 100 KB.
        let previous = (try? Data(contentsOf: url)) ?? Data()
        try? ((previous.count > 100_000 ? Data() : previous) + line).write(to: url, options: .atomic)
    }

    private var catalog: Projects {
        Projects(root: root.url, git: environment.map { Git(environment: $0) } ?? Git())
    }

    func refreshProjects() {
        projects = catalog.list()
        if !projects.contains(where: { $0.id == selectedProject }) { selectedProject = nil }
    }

    func createProject(name: String, slug: String, remote: String) async throws {
        let project = try await catalog.create(name: name, slug: slug, remote: remote)
        refreshProjects()
        selectedProject = project.id
    }

    func branch(of project: ProjectSummary) async -> String? {
        await catalog.branch(of: project)
    }

    func open(_ id: ProviderID, in project: ProjectSummary, resume: Bool) {
        // Sem o ambiente do shell as CLIs ainda não foram detectadas, e o menu não as oferece.
        guard let environment, requireConnection(id) else { return }
        let provider = CLIProvider(id: id, config: config, environment: environment)
        do {
            try store.open(.init(project: project.url, kind: .ai(id)), projectName: project.name, config: config) {
                try provider.launch(in: project.url, resume: resume)
            }
            tab[project.url] = .ai(id)
        } catch {
            sessionError = error.localizedDescription
        }
    }

    /// Manda uma tarefa para a IA. Sessão nova recebe como primeira mensagem; numa que já roda,
    /// o texto é só colado, e quem aperta Enter é o usuário.
    func start(_ prompt: String, with id: ProviderID, in project: ProjectSummary) {
        let prompt = Assignment.safe(prompt)
        guard !prompt.isEmpty, let environment, requireConnection(id) else { return }
        if let session = store.session(.init(project: project.url, kind: .ai(id))), session.isRunning {
            tab[project.url] = .ai(id)
            if session.isReadOnly {
                sessionError = "A sessão do \(id.displayName) é uma revisão, só de leitura. Encerre-a antes."
            } else if session.view.terminalStateSnapshot().bracketedPasteMode {
                // Com a colagem marcada, as quebras de linha não enviam a mensagem.
                session.view.pasteText(prompt)
            } else {
                // Num login ou pergunta, as quebras de linha responderiam por você.
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(prompt, forType: .string)
                sessionError = "A CLI ainda não está pronta para receber texto. Ele foi copiado: cole com ⌘V quando ela pedir a mensagem."
            }
            return
        }
        let provider = CLIProvider(id: id, config: config, environment: environment)
        do {
            try store.open(.init(project: project.url, kind: .ai(id)), projectName: project.name, config: config) {
                try provider.launch(in: project.url, resume: false, prompt: prompt)
            }
            tab[project.url] = .ai(id)
        } catch {
            sessionError = error.localizedDescription
        }
    }

    /// Abre outra IA só para revisar. Numa sessão que já roda não dá para garantir a leitura.
    func review(_ prompt: String, with id: ProviderID, in project: ProjectSummary) {
        let prompt = Assignment.safe(prompt)
        guard !prompt.isEmpty, let environment, requireConnection(id) else { return }
        let key = TerminalSession.ID(project: project.url, kind: .ai(id))
        guard store.session(key)?.isRunning != true else {
            sessionError = "Encerre a sessão do \(id.displayName) antes: a revisão abre em modo de leitura."
            return
        }
        let provider = CLIProvider(id: id, config: config, environment: environment)
        do {
            try store.open(key, projectName: project.name, config: config, readOnly: true) {
                try provider.launch(in: project.url, resume: false, prompt: prompt, readOnly: true)
            }
            tab[project.url] = .ai(id)
        } catch {
            sessionError = error.localizedDescription
        }
    }

    /// Conectadas e instaladas: as únicas que o app oferece.
    var installedProviders: [ProviderID] {
        ProviderID.allCases.filter { id in
            if isConnected(id), case .installed = clis[id] { true } else { false }
        }
    }

    private func requireConnection(_ id: ProviderID) -> Bool {
        if !isConnected(id) { sessionError = "Conecte o \(id.displayName) em Provedores antes." }
        return isConnected(id)
    }

    func alternative(to provider: ProviderID) -> ProviderID? {
        Assignment.alternative(to: provider, available: installedProviders, usage: usage.compactMapValues { try? $0.get() })
    }

    var closer: PhaseCloser {
        PhaseCloser(git: environment.map { Git(environment: $0) } ?? Git())
    }

    func closePhase(_ plan: PhaseCloser.Plan, tag: String, in project: ProjectSummary) async throws {
        try await exclusively(project.url) { try await closer.close(project.url, tag: tag, plan: plan) }
        await refresh()
    }

    func suggestedReviewer(author: ProviderID?) -> ProviderID? {
        let known = usage.compactMapValues { try? $0.get() }
        return Assignment.reviewer(author: author, available: installedProviders, usage: known)
    }

    func suggestion(for task: BacklogTask) -> Assignment.Suggestion {
        let context = project.flatMap { ProjectContext.read($0.url) } ?? ""
        return Assignment.suggest(for: task, rules: Assignment.rules(from: context))
    }

    /// Regrava `CLAUDE.md` e `AGENTS.md` a partir do contexto que está em disco.
    func updateGenerated(overwriteEdited: Bool = false) {
        guard let project, let context = ProjectContext.read(project.url) else { return }
        do {
            try ProjectContext.save(context, original: context, in: project.url, overwriteEdited: overwriteEdited)
        } catch ContextSaveError.generatedEdited(let files) {
            editedGenerated = files
        } catch {
            sessionError = "Não foi possível atualizar CLAUDE.md e AGENTS.md."
        }
        readHub()
    }

    func openShell(in project: ProjectSummary) {
        guard let environment else { return }
        do {
            try store.open(.init(project: project.url, kind: .shell), projectName: project.name, config: config) {
                SessionKind.shellLaunch(in: project.url, environment: environment)
            }
            tab[project.url] = .shell
        } catch {
            sessionError = error.localizedDescription
        }
    }

    var github: GitHub {
        environment.map { GitHub(environment: $0) } ?? GitHub()
    }

    func createRepository(_ options: RepositoryOptions, for project: ProjectSummary) async throws {
        try await exclusively(project.url) {
            let git = environment.map { Git(environment: $0) } ?? Git()
            let author = (try? await git.check(["config", "user.name"], in: project.url)) ?? ""
            try await github.createRepository(options, for: project.url, author: author, git: git)
        }
    }

    func close(_ id: TerminalSession.ID) async {
        await store.close(id)
        if tab[id.project] == id.kind { tab[id.project] = nil }
        if store.sessions(of: id.project).count < 2 { split.remove(id.project) }
    }

    // MARK: O que está na tela

    package var project: ProjectSummary? { projects.first { $0.id == selectedProject } }

    /// `nil` é o Quadro.
    var selectedKind: SessionKind? { project.flatMap { tab[$0.url] } }

    func select(_ kind: SessionKind?) {
        if let project { tab[project.url] = kind }
    }

    /// ⌘1 é o Quadro; os seguintes, as sessões na ordem das abas.
    package func selectTab(_ index: Int) {
        guard let project else { return }
        let sessions = store.sessions(of: project.url)
        if index == 0 {
            select(nil)
        } else if index <= sessions.count {
            select(sessions[index - 1].id.kind)
        }
    }

    /// A segunda sessão da tela dividida.
    var splitSession: TerminalSession? {
        guard let project, split.contains(project.url), let selectedKind else { return nil }
        return store.sessions(of: project.url).first { $0.id.kind != selectedKind }
    }

    package func toggleSplit() {
        guard let project else { return }
        let sessions = store.sessions(of: project.url)
        if splitSession != nil {
            split.remove(project.url)
        } else if sessions.count > 1 {
            split.insert(project.url)
            if selectedKind == nil { select(sessions[0].id.kind) }
        }
    }

    /// ⌘K: apaga a tela e a rolagem do terminal em foco.
    package func clearFocusedTerminal() {
        guard let view = NSApp.keyWindow?.firstResponder as? LocalProcessTerminalView else { return }
        view.feed(text: "\u{1b}[H\u{1b}[2J\u{1b}[3J")
        // Ctrl-L: a CLI redesenha a própria tela.
        view.send(data: [0x0C][...])
    }

    func isRunning(_ kind: SessionKind) -> Bool {
        project.map { store.session(.init(project: $0.url, kind: kind))?.isRunning == true } ?? false
    }

    func requestClose(_ session: TerminalSession) {
        if session.isRunning {
            closing = session.id
        } else {
            Task { await close(session.id) }
        }
    }

    // MARK: Acompanhar os arquivos

    /// As IAs mudam os arquivos por fora; a tela acompanha enquanto a janela existir.
    func watch() async {
        var tick = 0
        while !Task.isCancelled {
            readHub()
            if tick % 3 == 0 { await refreshGit() }
            // A cada 5 minutos. A primeira consulta é a da detecção.
            if tick > 0, tick % 150 == 0 { await refreshUsage() }
            tick += 1
            try? await Task.sleep(for: .seconds(2))
        }
    }

    func refresh() async {
        refreshProjects()
        readHub()
        await refreshGit()
        // Ao voltar para o app, o número não pode ser velho.
        if let usageReadAt, Date.now.timeIntervalSince(usageReadAt) > 60 { await refreshUsage() }
    }

    func readHub() {
        func read(_ file: String) -> String? {
            project.flatMap { ProjectFiles.read("hub/\(file).md", in: $0.url) }
        }
        // Só publica o que mudou, para a tela não se redesenhar à toa.
        let backlog = read("backlog")
        if backlog != backlogText {
            backlogText = backlog
            tasks = Backlog.parse(backlog ?? "")
        }
        let decisions = read("decisoes")
        if decisions != decisionsText { decisionsText = decisions }
        let context = project.flatMap { ProjectContext.read($0.url) }
        let fresh = context.map(Assignment.needsPlan) ?? false
        if fresh != needsPlan { needsPlan = fresh }
        let outOfDate = project.map { ProjectContext.generatedOutOfDate($0.url) } ?? false
        if outOfDate != contextOutOfDate { contextOutOfDate = outOfDate }
        if let project {
            // O nome do projeto é o título do contexto, que uma IA pode ter mudado.
            if let title = context?.split(whereSeparator: \.isNewline).first(where: { $0.hasPrefix("# ") }),
               title.dropFirst(2).trimmingCharacters(in: .whitespaces) != project.name {
                refreshProjects()
            }
            loadDraft(project)
        }
    }

    func refreshGit() async {
        guard let project, project.isGitRepo else {
            git = nil
            return
        }
        let preview = try? await saver.summary(project.url)
        // O projeto pode ter mudado enquanto o git rodava.
        if self.project?.id == project.id, preview != git { git = preview }
    }

    var hasUnsavedDrafts: Bool { drafts.values.contains(where: \.isDirty) }

    var sessionState: SessionState {
        SessionState(
            running: store.running.count, sessions: store.sessions.count, unsavedText: hasUnsavedDrafts,
            pendingWork: pendingWork > 0)
    }

    /// Texto digitado e não salvo nunca é trocado, a não ser que o usuário peça.
    func loadDraft(_ project: ProjectSummary, discarding: Bool = false) {
        if !discarding, drafts[project.url]?.isDirty == true { return }
        let draft = ProjectContext.read(project.url).map { ContextDraft(original: $0, text: $0) }
        if draft != drafts[project.url] { drafts[project.url] = draft }
    }

    func saveDraft(_ project: ProjectSummary, overwriteEdited: Bool) throws(ContextSaveError) {
        guard let draft = drafts[project.url] else { return }
        try ProjectContext.save(draft.text, original: draft.original, in: project.url, overwriteEdited: overwriteEdited)
        drafts[project.url] = ContextDraft(original: draft.text, text: draft.text)
        // O título do contexto é o nome do projeto.
        refreshProjects()
    }

    private static func resolveRoot(environment: [String: String], home: URL) -> RootLocation {
        RootLocation.resolve(
            environment: environment,
            preference: UserDefaults.standard.string(forKey: RootLocation.preferencesKey),
            home: home
        )
    }

    private func reload() {
        refreshProjects()
        warnings = []
        if let service = SyncedFolder.service(containing: root.url, home: home) {
            warnings.append("A pasta do Akale Hub está em \(service). Escolha outra nos Ajustes (⌘,): quem sincroniza é o GitHub.")
        }
        do {
            config = try HubConfig.load(root: root.url)
        } catch {
            config = HubConfig()
            warnings.append("\(error.message) O app está usando os valores padrão e não alterou o arquivo.")
        }
    }
}
