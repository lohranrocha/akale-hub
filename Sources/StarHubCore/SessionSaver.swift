import Foundation

/// Salvar sessão: commit e push do projeto (docs/arquitetura.md, seção 6). Nunca `--force`.
public struct SessionSaver: Sendable {
    public struct ChangedFile: Equatable, Sendable, Identifiable {
        public let path: String
        /// Por que pede confirmação separada; `nil` se não pede.
        public let risk: String?
        /// Identifica o conteúdo, não só o nome.
        let blob: String
        public var id: String { path + blob }
        var key: String { "\(blob) \(path)" }
    }

    public struct Preview: Equatable, Sendable {
        public let branch: String
        public let files: [ChangedFile]
        public let pendingCommits: Int
        /// Endereço exato para onde o envio vai; `nil` sem repositório remoto.
        public let destination: String?

        public var hasRemote: Bool { destination != nil }
        public var riskyPaths: Set<String> { Set(files.filter { $0.risk != nil }.map(\.path)) }
        /// O que confirmar: cada arquivo com o conteúdo que foi visto. Se mudar, pede de novo.
        public var approval: Set<String> { Set(files.filter { $0.risk != nil }.map(\.key)) }
    }

    /// Para a tela, sem ler o conteúdo de nada.
    public struct Summary: Equatable, Sendable {
        public let branch: String
        public let changed: Int
        public let pendingCommits: Int
    }

    public enum Commit: Equatable, Sendable {
        case committed(hash: String)
        case nothingToCommit
    }

    public enum Push: Equatable, Sendable {
        case pushed, nothingToPush, noRemote
        case failed(String)
    }

    public struct Result: Equatable, Sendable {
        public let commit: Commit
        public let push: Push

        public init(commit: Commit, push: Push) {
            self.commit = commit
            self.push = push
        }
    }

    public enum Refusal: Error, Equatable, LocalizedError {
        case notRepository, detachedHead, severalDestinations, destinationChanged, repositoryFilters, changedWhileSaving, gitBusy
        case inProgress(String)
        case riskyFiles([String])

        public var errorDescription: String? {
            switch self {
            case .notRepository: "Esta pasta não é um repositório git."
            case .detachedHead: "O repositório não está em nenhuma branch."
            case .severalDestinations: "O git está configurado para enviar a mais de um endereço. Deixe um só antes de salvar."
            case .destinationChanged: "O destino do envio mudou desde que a lista foi mostrada. Confira e salve de novo."
            case .repositoryFilters:
                "Este repositório tem filtros do git configurados, que rodariam programas ao salvar. Salve pelo Terminal se confiar neles."
            case .changedWhileSaving: "Algo mudou no repositório durante o salvamento. Nada foi enviado; tente de novo."
            case .gitBusy: "Outro git está usando este projeto agora. Espere ele terminar e tente de novo."
            case .inProgress(let operation): "Há um \(operation) pela metade. Termine ou desfaça antes de salvar."
            case .riskyFiles(let paths): "Estes arquivos pedem confirmação: \(paths.joined(separator: ", "))."
            }
        }
    }

    private let git: Git
    private let sizeLimit: Int
    /// Só para os testes: roda entre a conferência e o envio, onde algo de fora poderia mudar.
    private let beforePush: @Sendable () async throws -> Void

    public init(
        git: Git = Git(), sizeLimit: Int = 50_000_000,
        beforePush: @escaping @Sendable () async throws -> Void = {}
    ) {
        self.git = git
        self.sizeLimit = sizeLimit
        self.beforePush = beforePush
    }

    // MARK: Antes de salvar

    /// Para onde a branch atual é enviada.
    struct Target {
        let remote: String
        let ref: String
        let url: String
        let hasUpstream: Bool

        var tracking: String { "refs/remotes/\(remote)/\(ref.replacingOccurrences(of: "refs/heads/", with: ""))" }
    }

    private struct State {
        let gitDir: URL
        let branch: String
        let target: Target?
    }

    private func line(_ arguments: [String], in project: URL) async throws -> String? {
        let output = try await git.run(arguments, in: project)
        let value = output.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return output.status == 0 && !value.isEmpty ? value : nil
    }

    private func state(_ project: URL) async throws -> State {
        let gitDir = try await git.run(["rev-parse", "--absolute-git-dir"], in: project)
        let top = try await git.run(["rev-parse", "--show-prefix"], in: project)
        // Prefixo não vazio: a pasta está dentro de outro repositório, não é o dela.
        guard gitDir.status == 0, top.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw Refusal.notRepository
        }
        let folder = URL(filePath: gitDir.stdout.trimmingCharacters(in: .whitespacesAndNewlines), directoryHint: .isDirectory)

        // Antes de qualquer comando que leia os arquivos: os filtros rodariam nele.
        let filters = try await git.run(["config", "--local", "--name-only", "--get-regexp", "^filter\\."], in: project)
        if filters.stdout.split(whereSeparator: \.isNewline).contains(where: { !$0.hasPrefix("filter.lfs.") }) {
            throw Refusal.repositoryFilters
        }

        for (marker, operation) in [
            ("MERGE_HEAD", "merge"), ("rebase-merge", "rebase"), ("rebase-apply", "rebase"),
            ("CHERRY_PICK_HEAD", "cherry-pick"), ("REVERT_HEAD", "revert"),
        ] where FileManager.default.fileExists(atPath: folder.appending(path: marker).path(percentEncoded: false)) {
            throw Refusal.inProgress(operation)
        }
        guard let branch = try await line(["symbolic-ref", "--short", "-q", "HEAD"], in: project) else {
            throw Refusal.detachedHead
        }
        return State(gitDir: folder, branch: branch, target: try await target(project, branch: branch))
    }

    private func target(_ project: URL, branch: String) async throws -> Target? {
        let remote = try await line(["config", "--get", "branch.\(branch).remote"], in: project)
        let merge = try await line(["config", "--get", "branch.\(branch).merge"], in: project)
        let name = remote ?? "origin"
        let urls = try await git.run(["remote", "get-url", "--push", "--all", name], in: project)
        guard urls.status == 0 else { return nil }
        let url = urls.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.contains("\n") else { throw Refusal.severalDestinations }
        // O envio usa o endereço, não o apelido. Uma regra de reescrita o trocaria de novo no caminho.
        let rules = try await git.run(["config", "--get-regexp", "^url\\..*insteadof$"], in: project)
        let rewritten = rules.stdout.split(whereSeparator: \.isNewline).contains { rule in
            rule.split(separator: " ", maxSplits: 1).last.map { url.hasPrefix($0) } == true
        }
        guard !rewritten else { throw Refusal.destinationChanged }
        return Target(remote: name, ref: merge ?? "refs/heads/\(branch)", url: url, hasUpstream: remote != nil && merge != nil)
    }

    public func summary(_ project: URL) async throws -> Summary {
        let state = try await state(project)
        // Sem `check`: ele apararia o espaço que faz parte do primeiro estado.
        let status = try await git.run(["status", "--porcelain=v1", "-z", "--untracked-files=all"], in: project)
        guard status.status == 0 else { throw GitError(message: "git status falhou: \(status.stderr)") }
        return Summary(
            branch: state.branch, changed: Self.paths(fromStatus: status.stdout).count,
            pendingCommits: try await pending(project, state.target))
    }

    static func paths(fromStatus output: String) -> [String] {
        var fields = output.split(separator: "\0").map(String.init).makeIterator()
        var paths: [String] = []
        while let field = fields.next() {
            guard field.count > 3 else { continue }
            paths.append(String(field.dropFirst(3)))
            // Renomeado ou copiado traz o nome antigo no campo seguinte.
            if field.prefix(2).contains(where: { $0 == "R" || $0 == "C" }) { _ = fields.next() }
        }
        return paths
    }

    /// Os commits que o destino ainda não tem, pelo que o Mac sabe dele (sem usar a rede).
    private func unsent(_ project: URL, _ target: Target?) async throws -> [String] {
        guard let target else { return ["HEAD", "--not", "--remotes"] }
        let known = try await line(["rev-parse", "--verify", "-q", target.tracking], in: project) != nil
        return known ? ["HEAD", "--not", target.tracking] : ["HEAD"]
    }

    private func pending(_ project: URL, _ target: Target?) async throws -> Int {
        let range = try await unsent(project, target)
        return Int(try await line(["rev-list", "--count"] + range, in: project) ?? "") ?? 0
    }

    // MARK: Conferir o conteúdo

    /// Uma mudança de `git diff --raw`: o arquivo e o conteúdo (blob) que o git vai gravar.
    private struct Change {
        let mode: String
        let blob: String
        let path: String
    }

    private static func changes(fromRaw output: String) -> [Change] {
        var fields = output.split(separator: "\0").map(String.init).makeIterator()
        var result: [Change] = []
        while let field = fields.next() {
            let header = field.trimmingCharacters(in: .newlines)
            guard header.hasPrefix(":"), let path = fields.next() else { continue }
            let parts = header.split(separator: " ")
            if parts.count >= 5 { result.append(Change(mode: String(parts[1]), blob: String(parts[3]), path: path)) }
        }
        return result
    }

    private func risk(of change: Change, in project: URL) async throws -> String? {
        // Apagado, ou um submódulo: não há conteúdo a enviar.
        if change.mode == "000000" || change.mode == "160000" { return nil }
        if SecretScanner.isSecretName(change.path) { return "pode conter senha ou chave" }
        guard let size = try await line(["cat-file", "-s", change.blob], in: project).flatMap(Int.init) else {
            return "não deu para conferir"
        }
        if size > sizeLimit { return "arquivo muito grande" }
        // O blob é o que de fato vai no commit, mesmo que o arquivo mude ou suma depois.
        let content = try await git.run(["cat-file", "blob", change.blob], in: project)
        guard content.status == 0 else { return "não deu para conferir" }
        return SecretScanner.hasSecretContent(content.stdout) ? "tem o que parece uma senha ou chave" : nil
    }

    /// Prepara tudo num índice separado: o do usuário só muda se o commit acontecer.
    private func staged(_ project: URL, _ state: State) async throws -> (index: URL, git: Git, files: [ChangedFile]) {
        let files = FileManager.default
        let index = files.temporaryDirectory.appending(path: "akalehub-index-\(UUID().uuidString)")
        let real = state.gitDir.appending(path: "index")
        if files.fileExists(atPath: real.path(percentEncoded: false)) { try files.copyItem(at: real, to: index) }
        let separate = git.adding(["GIT_INDEX_FILE": index.path(percentEncoded: false)])
        try await separate.check(["add", "-A"], in: project)
        let diff = try await separate.run(["diff", "--cached", "--raw", "-z", "--no-renames", "--abbrev=64"], in: project)
        guard diff.status == 0 else { throw GitError(message: "git diff falhou: \(diff.stderr)") }
        var result: [ChangedFile] = []
        for change in Self.changes(fromRaw: diff.stdout) {
            result.append(ChangedFile(path: change.path, risk: try await risk(of: change, in: project), blob: change.blob))
        }
        return (index, separate, result)
    }

    /// Segredos que já estão em commits ainda não enviados, mesmo que apagados depois.
    private func secretsInHistory(_ project: URL, range: [String]) async throws -> [ChangedFile] {
        // Sem commit nenhum, não há histórico.
        guard try await line(["rev-parse", "--verify", "-q", "HEAD"], in: project) != nil else { return [] }
        let log = try await git.run(
            ["log", "--format=", "--raw", "-z", "--no-renames", "--abbrev=64", "--diff-filter=ACMT", "-m"] + range,
            in: project)
        guard log.status == 0 else { throw GitError(message: "git log falhou: \(log.stderr)") }
        var seen: Set<String> = []
        var result: [ChangedFile] = []
        for change in Self.changes(fromRaw: log.stdout) where seen.insert("\(change.blob) \(change.path)").inserted {
            if let risk = try await risk(of: change, in: project) {
                result.append(ChangedFile(path: change.path, risk: "num commit ainda não enviado: \(risk)", blob: change.blob))
            }
        }
        return result
    }

    public func preview(_ project: URL) async throws -> Preview {
        let state = try await state(project)
        let prepared = try await staged(project, state)
        try? FileManager.default.removeItem(at: prepared.index)
        var files = prepared.files
        let range = try await unsent(project, state.target)
        for old in try await secretsInHistory(project, range: range) where !files.contains(where: { $0.key == old.key }) {
            files.append(old)
        }
        return Preview(
            branch: state.branch, files: files, pendingCommits: try await pending(project, state.target),
            destination: state.target?.url)
    }

    // MARK: Salvar

    private static func refuse(_ files: [ChangedFile], without approved: Set<String>) throws {
        let unapproved = files.filter { $0.risk != nil && !approved.contains($0.key) }.map(\.path)
        guard unapproved.isEmpty else { throw Refusal.riskyFiles(Set(unapproved).sorted()) }
    }

    /// `approved` vem de `Preview.approval`; `destination` é o endereço que a pessoa viu.
    public func save(
        _ project: URL, message: String, approved: Set<String> = [], destination: String? = nil, date: Date = .now
    ) async throws -> Result {
        // Relido agora: uma IA pode ter criado arquivos desde que a lista foi mostrada.
        let state = try await state(project)
        if let destination, state.target?.url != destination { throw Refusal.destinationChanged }
        let head = try await line(["rev-parse", "--verify", "-q", "HEAD"], in: project)

        let (commit, sent) = try await commitChanges(project, state, head: head, message: message, approved: approved, date: date)
        guard let sent else { return Result(commit: commit, push: .nothingToPush) }
        try await beforePush()
        return Result(commit: commit, push: try await push(project, state, commit: sent, approved: approved))
    }

    /// Faz o commit exatamente da árvore conferida. Devolve também o commit a enviar.
    private func commitChanges(
        _ project: URL, _ state: State, head: String?, message: String, approved: Set<String>, date: Date
    ) async throws -> (Commit, String?) {
        let real = state.gitDir.appending(path: "index")
        let lock = state.gitDir.appending(path: "index.lock")
        // Um git de uma IA segura a trava por instantes: vale esperar um pouco antes de desistir.
        for _ in 0..<20 where FileManager.default.fileExists(atPath: lock.path(percentEncoded: false)) {
            try await Task.sleep(for: .milliseconds(100))
        }
        guard !FileManager.default.fileExists(atPath: lock.path(percentEncoded: false)) else { throw Refusal.gitBusy }
        let before = try? Data(contentsOf: real)
        let prepared = try await staged(project, state)
        defer { try? FileManager.default.removeItem(at: prepared.index) }
        try Self.refuse(prepared.files, without: approved)
        guard !prepared.files.isEmpty else { return (.nothingToCommit, head) }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        let typed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        let tree = try await prepared.git.check(["write-tree"], in: project)
        var arguments = ["commit-tree", tree, "-m", typed.isEmpty ? "Salva sessão de \(formatter.string(from: date))" : typed]
        if let head { arguments += ["-p", head] }
        if try await line(["config", "--type=bool", "--get", "commit.gpgsign"], in: project) == "true" { arguments.append("-S") }
        let new = try await git.check(arguments, in: project)

        // Só avança a branch se ela ainda estiver onde estava.
        let moved = try await git.run(
            ["update-ref", "refs/heads/\(state.branch)", new, head ?? String(repeating: "0", count: new.count)], in: project)
        guard moved.status == 0 else { throw Refusal.changedWhileSaving }

        if !(try install(prepared.index, over: real, lock: lock, unlessChangedFrom: before)) {
            // Alguém mexeu no índice: só o alinha com o commit, sem tocar nos arquivos.
            try await git.check(["reset", "-q"], in: project)
        }
        return (.committed(hash: String(new.prefix(7))), new)
    }

    /// Troca o índice com a trava que o próprio git usa, para nenhum outro escrever ao mesmo tempo.
    private func install(_ prepared: URL, over real: URL, lock: URL, unlessChangedFrom before: Data?) throws -> Bool {
        let descriptor = open(lock.path(percentEncoded: false), O_CREAT | O_EXCL | O_WRONLY, 0o644)
        guard descriptor >= 0 else { return false }
        close(descriptor)
        do {
            guard (try? Data(contentsOf: real)) == before else {
                try FileManager.default.removeItem(at: lock)
                return false
            }
            try Data(contentsOf: prepared).write(to: lock)
            guard rename(lock.path(percentEncoded: false), real.path(percentEncoded: false)) == 0 else {
                throw CocoaError(.fileWriteUnknown)
            }
            return true
        } catch {
            try? FileManager.default.removeItem(at: lock)
            throw error
        }
    }

    /// Envia o commit conferido para o endereço conferido, e só para a branch dele.
    private func push(_ project: URL, _ state: State, commit: String, approved: Set<String>) async throws -> Push {
        guard let target = state.target else { return .noRemote }
        // Pergunta ao destino o que ele tem; se não der para saber, confere o histórico inteiro.
        let remote = try await git.run(["ls-remote", target.url, target.ref], in: project)
        guard remote.status == 0 else { return .failed(Self.explain(remote)) }
        let known = remote.stdout.split(whereSeparator: \.isWhitespace).first.map(String.init)
        if known == commit {
            try await remember(commit, target, branch: state.branch, in: project)
            return .nothingToPush
        }
        var range = [commit]
        if let known, try await git.run(["cat-file", "-e", "\(known)^{commit}"], in: project).status == 0 {
            range += ["--not", known]
        }
        try Self.refuse(try await secretsInHistory(project, range: range), without: approved)

        let output = try await git.run(["push", "--no-follow-tags", target.url, "\(commit):\(target.ref)"], in: project)
        guard output.status == 0 else { return .failed(Self.explain(output)) }
        try await remember(commit, target, branch: state.branch, in: project)
        return .pushed
    }

    /// Enviando pelo endereço, o git não anota sozinho o que o destino passou a ter.
    private func remember(_ commit: String, _ target: Target, branch: String, in project: URL) async throws {
        _ = try await git.run(["update-ref", target.tracking, commit], in: project)
        if !target.hasUpstream {
            _ = try await git.run(["config", "branch.\(branch).remote", target.remote], in: project)
            _ = try await git.run(["config", "branch.\(branch).merge", target.ref], in: project)
        }
    }

    /// Senha ou token embutidos num endereço não aparecem na tela.
    public static func redacted(_ text: String) -> String {
        text.replacing(/:\/\/[^\/\s@]+@/, with: "://•••@")
    }

    static func explain(_ output: Command.Output) -> String {
        let detail = redacted(output.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        let lower = detail.lowercased()
        let reason = if output.status == SIGTERM || output.status == SIGKILL {
            "O GitHub demorou demais para responder."
        } else if ["authentication failed", "could not read username", "permission denied", "repository not found"]
            .contains(where: lower.contains) {
            "O GitHub recusou o acesso: confira o login e o endereço do repositório."
        } else if lower.contains("[rejected]") || lower.contains("fetch first") {
            "O GitHub tem commits que não estão no Mac. É preciso trazê-los (git pull) antes."
        } else if lower.contains("could not resolve host") || lower.contains("unable to access") {
            "Sem conexão com o GitHub."
        } else {
            "O envio falhou."
        }
        return detail.isEmpty ? reason : "\(reason)\n\(detail)"
    }

    /// Define o `origin` de um projeto que ainda não tem.
    public func setRemote(_ url: String, in project: URL) async throws {
        let url = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Projects.isValid(remote: url) else { throw ProjectError.invalidRemote }
        try await git.check(["remote", "add", "origin", url], in: project)
    }
}
