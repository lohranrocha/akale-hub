import Foundation

/// Fechar uma fase: conferir pendências, registrar no diário e marcar a versão com uma tag.
public struct PhaseCloser: Sendable {
    public struct Plan: Equatable, Sendable {
        public let suggestedTag: String
        public let openTasks: [String]
        public let openCriteria: [String]

        public var isComplete: Bool { openTasks.isEmpty && openCriteria.isEmpty }
    }

    public enum Refusal: Error, Equatable, LocalizedError {
        case unsavedWork, noRemote, invalidTag, tagExists, planChanged
        case failed(String)

        public var errorDescription: String? {
            switch self {
            case .unsavedWork: "Há mudanças ou commits ainda não enviados. Salve a sessão antes de fechar a fase."
            case .noRemote: "O projeto não tem repositório no GitHub. Crie um no Salvar sessão."
            case .invalidTag: "Nome de versão inválido: use letras, números, ponto e hífen."
            case .tagExists: "Já existe uma versão com esse nome."
            case .planChanged: "As pendências mudaram desde que a janela abriu. Confira de novo."
            case .failed(let reason): reason
            }
        }
    }

    private let git: Git

    /// Só para os testes: rodam onde uma IA poderia agir no meio do fechamento.
    private let afterCommit: @Sendable () async throws -> Void

    public init(git: Git = Git(), afterCommit: @escaping @Sendable () async throws -> Void = {}) {
        self.git = git
        self.afterCommit = afterCommit
    }

    public func plan(_ project: URL) async throws -> Plan {
        let backlog = ProjectFiles.read("hub/backlog.md", in: project) ?? ""
        let context = ProjectFiles.read("hub/contexto.md", in: project) ?? ""
        let tags = try await git.check(["tag", "--list", "fase-*"], in: project)
        let numbers = tags.split(whereSeparator: \.isNewline).compactMap { Int($0.dropFirst(5).prefix { $0.isNumber }) }
            // Uma tag absurda, vinda de fora, não pode estourar a conta.
            .filter { $0 < 1_000_000 }
        return Plan(
            suggestedTag: "fase-\((numbers.max() ?? 0) + 1)",
            openTasks: Backlog.parse(backlog).filter { $0.status != .done }.map { "\($0.id) \($0.title)" },
            openCriteria: Self.openCriteria(in: context))
    }

    /// Caixas ainda desmarcadas da seção "Pronto…" do contexto.
    static func openCriteria(in context: String) -> [String] {
        var inside = false
        return Markdown.parse(context).compactMap { block in
            if case .heading(_, let text) = block { inside = text.lowercased().hasPrefix("pronto") }
            if inside, case .item(let item) = block, case .task(done: false) = item.marker { return item.text }
            return nil
        }
    }

    /// Só sobre um projeto já salvo e enviado: a tag aponta para o que foi conferido, e a branch
    /// e a tag chegam juntas ao GitHub, ou nenhuma delas.
    public func close(_ project: URL, tag: String, plan: Plan, date: Date = .now) async throws {
        guard tag.wholeMatch(of: /[A-Za-z0-9]([A-Za-z0-9._-]{0,60}[A-Za-z0-9])?/) != nil, !tag.contains("..") else {
            throw Refusal.invalidTag
        }
        let saver = SessionSaver(git: git)
        let before = try await saver.preview(project)
        guard let destination = before.destination else { throw Refusal.noRemote }
        let message = "Fecha a \(tag)"
        func config(_ key: String, default value: String) async throws -> String {
            let output = try await git.run(["config", "--get", key], in: project)
            let found = output.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            return output.status == 0 && !found.isEmpty ? found : value
        }
        let remote = try await config("branch.\(before.branch).remote", default: "origin")
        let ref = try await config("branch.\(before.branch).merge", default: "refs/heads/\(before.branch)")
        // Lido uma vez só: o que uma IA commitar depois disto não vai junto.
        var head = try await git.check(["rev-parse", "HEAD"], in: project)

        // Um commit pendente só vale se for o de uma tentativa anterior: pelo conteúdo, não pelo título.
        var retrying = false
        if before.pendingCommits == 1 {
            let subject = try await git.check(["log", "-1", "--format=%s", head], in: project)
            let touched = try await git.check(["diff-tree", "--no-commit-id", "--name-only", "-r", head], in: project)
            retrying = subject == message && touched == "hub/decisoes.md"
        }
        guard try await saver.summary(project).changed == 0, before.pendingCommits == 0 || retrying else {
            throw Refusal.unsavedWork
        }
        // O commit que a versão tem no destino; vazio se ela não está lá.
        func publishedTag() async throws -> String? {
            let listed = try await git.run(["ls-remote", destination, "refs/tags/\(tag)^{}", "refs/tags/\(tag)"], in: project)
            guard listed.status == 0 else { throw Refusal.failed(SessionSaver.explain(listed)) }
            // A linha com ^{} aponta o commit; vem depois da que aponta a tag.
            return listed.stdout.split(whereSeparator: \.isNewline).last?
                .split(whereSeparator: \.isWhitespace).first.map(String.init)
        }
        let local = try await git.run(["rev-parse", "--verify", "-q", "refs/tags/\(tag)^{commit}"], in: project)
        if local.status == 0 {
            // Só no Mac e no ponto atual: sobra de uma tentativa que não chegou a enviar.
            let leftover = local.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == head
            guard leftover, try await publishedTag() == nil else { throw Refusal.tagExists }
            try await git.check(["tag", "-d", tag], in: project)
        }
        let now = try await self.plan(project)
        guard now.openTasks == plan.openTasks, now.openCriteria == plan.openCriteria else { throw Refusal.planChanged }

        // O destino precisa ter exatamente o que já foi conferido.
        let listed = try await git.run(["ls-remote", destination, ref], in: project)
        guard listed.status == 0 else { throw Refusal.failed(SessionSaver.explain(listed)) }
        let published = listed.stdout.split(whereSeparator: \.isWhitespace).first.map(String.init)
        let expected = retrying ? try await git.check(["rev-parse", "\(head)^"], in: project) : head
        guard published == expected else { throw Refusal.unsavedWork }

        if !retrying { head = try await commitDiary(project, tag: tag, plan: plan, date: date, base: head, branch: before.branch) }
        try await afterCommit()

        try await git.check(["tag", "-a", tag, "-m", message, head], in: project)
        let pushed = try await git.run(
            [
                "push", "--atomic", "--no-follow-tags", destination,
                "\(head):\(ref)", "refs/tags/\(tag):refs/tags/\(tag)",
            ], in: project)
        // Uma resposta perdida não quer dizer que não chegou: pergunta ao destino.
        let arrived = pushed.status != 0 ? try? await publishedTag() == head : true
        guard arrived == true else {
            // Nada chegou ao remoto; sem a tag local, dá para tentar de novo.
            _ = try await git.run(["tag", "-d", tag], in: project)
            throw Refusal.failed(SessionSaver.explain(pushed))
        }
        let tracking = "refs/remotes/\(remote)/\(ref.replacingOccurrences(of: "refs/heads/", with: ""))"
        _ = try await git.run(["update-ref", tracking, head], in: project)
    }

    /// Commit só do diário, sobre `base`, num índice separado. Devolve `base` se não houve o que anotar.
    private func commitDiary(
        _ project: URL, tag: String, plan: Plan, date: Date, base: String, branch: String
    ) async throws -> String {
        let file = project.appending(path: "hub/decisoes.md")
        let original = try? Data(contentsOf: file)
        guard try record(project, tag: tag, plan: plan, date: date) else { return base }
        let index = FileManager.default.temporaryDirectory.appending(path: "akalehub-index-\(UUID().uuidString)")
        let separate = git.adding(["GIT_INDEX_FILE": index.path(percentEncoded: false)])
        defer { try? FileManager.default.removeItem(at: index) }
        do {
            try await separate.check(["read-tree", base], in: project)
            try await separate.check(["add", "--", "hub/decisoes.md"], in: project)
            let tree = try await separate.check(["write-tree"], in: project)
            let new = try await git.check(["commit-tree", tree, "-p", base, "-m", "Fecha a \(tag)"], in: project)
            let moved = try await git.run(["update-ref", "refs/heads/\(branch)", new, base], in: project)
            guard moved.status == 0 else { throw Refusal.unsavedWork }
            _ = try await git.run(["reset", "-q", "--", "hub/decisoes.md"], in: project)
            return new
        } catch {
            // Sem commit, o diário volta como estava, para a próxima tentativa não ficar presa.
            try original?.write(to: file, options: .atomic)
            throw error
        }
    }

    /// Entrada nova no topo do diário.
    /// `false` se não há diário ou se a fase já está anotada nele.
    private func record(_ project: URL, tag: String, plan: Plan, date: Date) throws -> Bool {
        guard let diary = ProjectFiles.read("hub/decisoes.md", in: project), !diary.contains("Fase fechada (\(tag))")
        else { return false }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let pending = plan.openTasks + plan.openCriteria
        let entry = """
            ## \(formatter.string(from: date)) · Fase fechada (\(tag))
            - Decisão: fechar a fase e marcar a versão `\(tag)` no GitHub.
            - Ficou em aberto: \(pending.isEmpty ? "nada" : pending.joined(separator: "; ")).
            - Quem opinou: o dono do projeto, pelo Akale Hub.


            """
        // Antes da primeira entrada; sem nenhuma, no fim.
        let position = diary.range(of: "\n## ").map { diary.index(after: $0.lowerBound) }
        var text = diary
        if let position {
            text.insert(contentsOf: entry, at: position)
        } else {
            text += "\n" + entry
        }
        try Data(text.utf8).write(to: project.appending(path: "hub/decisoes.md"), options: .atomic)
        return true
    }
}
