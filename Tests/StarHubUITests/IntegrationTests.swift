import AppKit
import StarHubCore
import SwiftTerm
import Testing

@testable import StarHubUI

/// O texto que está no terminal, como o usuário o vê.
@MainActor
private func screen(_ session: TerminalSession) -> String {
    session.view.selectAll(nil)
    defer { session.view.selectNone() }
    return session.view.getSelection() ?? ""
}

@MainActor
private func type(_ text: String, into session: TerminalSession) {
    session.view.send(data: ArraySlice(Array(text.utf8)))
}

@MainActor
private func wait(_ seconds: Double = 15, until condition: () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + .seconds(seconds)
    while ContinuousClock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(100))
    }
    return condition()
}

/// Pasta raiz, git e CLIs falsas só deste teste.
struct Sandbox {
    let folder: URL
    let environment: [String: String]

    init() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "starhub-\(UUID().uuidString)", directoryHint: .isDirectory)
        let bin = folder.appending(path: "bin", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        for name in ["claude", "codex", "agy"] {
            // Responde a versão e o limite; aberta, apresenta-se e repete o que recebe.
            let usage = [
                "claude": #"-p) printf '%s' '{"local_command":"usage","result":"Current session: 41% used\nCurrent week (all models): 83% used"}'; exit ;;"#,
                "codex": #"app-server) echo '{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":12,"windowDurationMins":300}}}}'; exit ;;"#,
                // Esgotado, renovando daqui a duas horas.
                "agy": "usage) printf 'Gemini Models\\tWeekly Limit Remaining\\t0%%\\t\(Date(timeIntervalSinceNow: 7500).ISO8601Format())\\n'; exit ;;",
            ][name]!
            let script = """
                #!/bin/sh
                case "$1" in
                  --version) echo '9.9.9'; exit ;;
                  auth) echo '{"loggedIn": true, "authMethod": "claude.ai"}'; exit ;;
                  login) [ "$2" = status ] && echo 'Logged in using ChatGPT'; exit ;;
                  \(usage)
                esac
                # Como as CLIs de verdade, avisa que aceita colagem marcada.
                printf '\\033[?2004h'
                echo "FALSA \(name) em $(basename "$PWD") [$*]"
                while read line; do echo "\(name) recebeu: $line"; done
                """
            let url = bin.appending(path: name)
            try Data(script.utf8).write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path(percentEncoded: false))
        }
        let gitconfig = folder.appending(path: "gitconfig")
        try Data("[user]\n\tname = Teste\n\temail = teste@example.com\n".utf8).write(to: gitconfig)
        environment = [
            "PATH": "\(bin.path(percentEncoded: false)):/usr/bin:/bin", "SHELL": "/bin/sh",
            "HOME": folder.path(percentEncoded: false),
            "GIT_CONFIG_GLOBAL": gitconfig.path(percentEncoded: false), "GIT_CONFIG_NOSYSTEM": "1",
            "STARHUB_ROOT": folder.appending(path: "raiz").path(percentEncoded: false),
        ]
    }

    @MainActor
    func model(connecting: Bool = true) async -> AppModel {
        let environment = environment
        let bin = folder.appending(path: "lixeira", directoryHint: .isDirectory)
        let model = AppModel(
            processEnvironment: environment,
            loadShell: { ShellEnvironment(variables: environment, warning: nil) },
            trash: { url in
                try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: url, to: bin.appending(path: url.lastPathComponent))
            })
        await model.detectCLIs()
        if connecting {
            for id in ProviderID.allCases { await model.connect(id) }
        }
        return model
    }

    func remove() { try? FileManager.default.removeItem(at: folder) }
}

@MainActor
@Test func cicloCompletoNoApp() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.remove() }
    let model = await sandbox.model()

    // 1. Criar projeto.
    try await model.createProject(name: "Ciclo", slug: "ciclo", remote: "")
    let project = try #require(model.projects.first)
    #expect(model.selectedProject == project.id)
    #expect(project.hasHub && project.isGitRepo)

    // 2. As três IAs abrem na pasta do projeto, mostram texto e recebem o que se digita.
    for id in ProviderID.allCases { model.open(id, in: project, resume: false) }
    #expect(model.sessionError == nil)
    #expect(model.store.running.count == 3)
    for session in model.store.sessions {
        guard case .ai(let id) = session.id.kind else { continue }
        let name = id.executableName
        #expect(await wait { screen(session).contains("FALSA \(name) em ciclo") }, "\(name): \(screen(session))")
        type("oi\r", into: session)
        #expect(await wait { screen(session).contains("\(name) recebeu: oi") }, "\(name): \(screen(session))")
    }

    // Terminal comum.
    model.openShell(in: project)
    let shell = try #require(model.store.session(.init(project: project.url, kind: .shell)))
    type("echo soma-$((20+22))\r", into: shell)
    #expect(await wait { screen(shell).contains("soma-42") }, "\(screen(shell))")

    // 3. Editar o contexto atualiza os gerados.
    model.loadDraft(project)
    model.drafts[project.url]?.text += "\nLinha do teste.\n"
    #expect(model.hasUnsavedDrafts)
    try model.saveDraft(project, overwriteEdited: false)
    #expect(!model.hasUnsavedDrafts)
    for file in ContextFiles.names {
        #expect(try String(contentsOf: project.url.appending(path: file), encoding: .utf8).contains("Linha do teste."))
    }

    // 4. Salvar sessão, com um repositório local no lugar do GitHub.
    let remote = sandbox.folder.appending(path: "remoto.git", directoryHint: .isDirectory)
    let git = Git(environment: sandbox.environment)
    try await git.check(["init", "--bare", "-b", "main", remote.path(percentEncoded: false)], in: sandbox.folder)
    try await git.check(["remote", "add", "origin", remote.path(percentEncoded: false)], in: project.url)
    let saved = try await model.saver.save(project.url, message: "Do teste")
    #expect(saved.push == .pushed)

    // 5. Restaurar numa pasta limpa e abrir no app.
    let other = try Sandbox()
    defer { other.remove() }
    let restoredRoot = other.folder.appending(path: "raiz/projetos", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: restoredRoot, withIntermediateDirectories: true)
    try await git.check(["clone", remote.path(percentEncoded: false), "ciclo"], in: restoredRoot)
    let restored = await other.model()
    let again = try #require(restored.projects.first)
    #expect(again.name == "Ciclo" && again.hasHub && again.isGitRepo)
    restored.loadDraft(again)
    #expect(restored.drafts[again.url]?.text.contains("Linha do teste.") == true)

    // Os limites aparecem para as três, e a esgotada diz quando volta.
    #expect((try? model.usage[.claude]?.get())?.fiveHour?.usedPercent == 41)
    #expect((try? model.usage[.codex]?.get())?.fiveHour?.usedPercent == 12)
    #expect((try? model.usage[.gemini]?.get())?.blockedUntil != nil)

    // Encerrar não deixa processo.
    let pids = model.store.sessions.map(\.view.process.shellPid)
    await model.store.terminateAll()
    #expect(await wait { model.store.running.isEmpty && pids.allSatisfy { kill($0, 0) != 0 } })
}

/// Abre as CLIs de verdade, sem enviar nada a nenhuma IA (não gasta cota):
/// `STARHUB_REAL=1 swift test --filter clisDeVerdade`
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["STARHUB_REAL"] != nil))
func clisDeVerdadeMostramTexto() async throws {
    let sandbox = try Sandbox()
    defer { sandbox.remove() }
    let shell = await ShellEnvironment.load()
    var process = ProcessInfo.processInfo.environment
    process["STARHUB_ROOT"] = sandbox.environment["STARHUB_ROOT"]
    let model = AppModel(processEnvironment: process) { shell }
    await model.detectCLIs()
    for id in ProviderID.allCases { await model.connect(id) }
    try await model.createProject(name: "Real", slug: "real", remote: "")
    let project = try #require(model.projects.first)

    for id in ProviderID.allCases {
        // Com uma tarefa: a CLI tem de aceitá-la. A pasta é nova, então ela pede confiança antes de enviar.
        model.start("Responda apenas: ok", with: id, in: project)
        let session = try #require(model.store.session(.init(project: project.url, kind: .ai(id))))
        let drew = await wait(30) { screen(session).filter(\.isLetter).count > 40 }
        #expect(drew, "\(id.executableName) não mostrou texto")
        // A primeira tela costuma ser de carregamento; espera ela assentar.
        try? await Task.sleep(for: .seconds(8))
        #expect(session.isRunning, "\(id.executableName) encerrou sozinho")
        #expect(!screen(session).contains("Update available"), "\(id.executableName) pede atualização")
        print("--- tela de \(id.executableName) ---")
        print(screen(session).split(separator: "\n").map(String.init).filter { !$0.isEmpty }.prefix(12).joined(separator: "\n"))
    }
    await model.store.terminateAll()

    // A revisão, com o modo de leitura de cada CLI: a opção tem de ser aceita.
    for id in ProviderID.allCases {
        await model.close(.init(project: project.url, kind: .ai(id)))
        model.review("Responda apenas: ok", with: id, in: project)
        let session = try #require(model.store.session(.init(project: project.url, kind: .ai(id))))
        let drew = await wait(30) { screen(session).filter(\.isLetter).count > 40 }
        try? await Task.sleep(for: .seconds(4))
        #expect(drew && session.isRunning, "\(id.executableName) em modo de leitura: \(screen(session))")
    }
    await model.store.terminateAll()

    // Os limites de uso, pelos comandos de cada CLI.
    for id in ProviderID.allCases {
        if case .installed(let installation) = model.clis[id] {
            let account = installation.account
            print("conta \(id.executableName): entrou=\(String(describing: account.loggedIn)) e-mail=\(account.email.map(Account.masked) ?? "-") plano=\(account.plan ?? "-")")
        }
    }
    for id in ProviderID.allCases {
        let usage = try #require(model.usage[id], "\(id.executableName) sem consulta")
        print("limite \(id.executableName):", usage)
        #expect((try? usage.get())?.windows.isEmpty == false, "\(id.executableName)")
    }
}

/// Restaura um projeto de verdade numa pasta limpa, com o login do Mac. Só lê o repositório:
/// `STARHUB_RESTORE=https://github.com/voce/projeto.git swift test --filter restauraDoGitHub`
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["STARHUB_RESTORE"] != nil))
func restauraDoGitHub() async throws {
    let url = ProcessInfo.processInfo.environment["STARHUB_RESTORE"]!
    #expect(Projects.isValid(remote: url))
    let sandbox = try Sandbox()
    defer { sandbox.remove() }
    let projects = sandbox.folder.appending(path: "raiz/projetos", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: projects, withIntermediateDirectories: true)

    let shell = await ShellEnvironment.load()
    try await Git(environment: shell.variables).check(["clone", "--", url, "restaurado"], in: projects)

    var process = ProcessInfo.processInfo.environment
    process["STARHUB_ROOT"] = sandbox.environment["STARHUB_ROOT"]
    let model = AppModel(processEnvironment: process) { shell }
    await model.detectCLIs()
    let project = try #require(model.projects.first)
    #expect(project.hasHub && project.isGitRepo)

    model.selectedProject = project.id
    await model.refresh()
    #expect(model.git?.branch == "main")
    #expect(model.git?.changed == 0)
    #expect(model.drafts[project.url]?.text.hasPrefix("# ") == true)
    #expect(!model.tasks.isEmpty)
    for file in ContextFiles.names {
        let content = try String(contentsOf: project.url.appending(path: file), encoding: .utf8)
        #expect(ContextFiles.isUntouched(content), "\(file) não bate com o contexto")
    }
    print("restaurado:", project.name, "·", model.tasks.count, "tarefa(s)")
}

/// Envia de verdade: **cria um commit** no repositório indicado. Use um de teste.
/// `STARHUB_PUSH=https://github.com/voce/teste.git swift test --filter enviaAoGitHub`
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["STARHUB_PUSH"] != nil))
func enviaAoGitHub() async throws {
    let url = ProcessInfo.processInfo.environment["STARHUB_PUSH"]!
    #expect(Projects.isValid(remote: url))
    let sandbox = try Sandbox()
    defer { sandbox.remove() }
    let projects = sandbox.folder.appending(path: "raiz/projetos", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: projects, withIntermediateDirectories: true)
    let shell = await ShellEnvironment.load()
    let git = Git(environment: shell.variables)
    try await git.check(["clone", "--", url, "envio"], in: projects)

    var process = ProcessInfo.processInfo.environment
    process["STARHUB_ROOT"] = sandbox.environment["STARHUB_ROOT"]
    let model = AppModel(processEnvironment: process) { shell }
    await model.detectCLIs()
    let project = try #require(model.projects.first)
    model.selectedProject = project.id
    model.loadDraft(project)
    model.drafts[project.url]?.text += "\nEnvio testado em \(Date.now.ISO8601Format()).\n"
    try model.saveDraft(project, overwriteEdited: false)

    let preview = try await model.saver.preview(project.url)
    #expect(preview.riskyPaths.isEmpty)
    let result = try await model.saveSession(
        project, message: "Testa o envio pelo Akale Hub", approved: [], destination: preview.destination)
    #expect(result.push == .pushed)

    let head = try await git.check(["rev-parse", "HEAD"], in: project.url)
    #expect(try await git.check(["ls-remote", "origin", "refs/heads/main"], in: project.url).hasPrefix(head))
    print("enviado para", preview.destination ?? "-", "·", head.prefix(7))
}
