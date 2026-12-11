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
        case unsavedWork, noRemote, invalidTag, tagExists
        case failed(String)

        public var errorDescription: String? {
            switch self {
            case .unsavedWork: "Há mudanças ou commits ainda não enviados. Salve a sessão antes de fechar a fase."
            case .noRemote: "O projeto não tem repositório no GitHub. Crie um no Salvar sessão."
            case .invalidTag: "Nome de versão inválido: use letras, números, ponto e hífen."
            case .tagExists: "Já existe uma versão com esse nome."
            case .failed(let reason): reason
            }
        }
    }

    private let git: Git

    public init(git: Git = Git()) { self.git = git }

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
        guard before.hasRemote else { throw Refusal.noRemote }
        let message = "Fecha a \(tag)"
        // Um commit pendente só vale se for o de uma tentativa anterior de fechar esta fase.
        var retrying = false
        if before.pendingCommits == 1 {
            retrying = try await git.check(["log", "-1", "--format=%s"], in: project) == message
        }
        guard try await saver.summary(project).changed == 0, before.pendingCommits == 0 || retrying else { throw Refusal.unsavedWork }
        guard try await git.run(["rev-parse", "--verify", "-q", "refs/tags/\(tag)"], in: project).status != 0 else {
            throw Refusal.tagExists
        }

        if !retrying {
            let base = try await git.check(["rev-parse", "HEAD"], in: project)
            if try record(project, tag: tag, plan: plan, date: date) {
                try await git.check(["add", "--", "hub/decisoes.md"], in: project)
                try await git.check(["commit", "-m", message, "--", "hub/decisoes.md"], in: project)
                // Uma IA pode ter commitado no meio: o que ela fez não foi conferido.
                guard try await git.check(["rev-parse", "HEAD^"], in: project) == base else { throw Refusal.unsavedWork }
            }
        }
        let head = try await git.check(["rev-parse", "HEAD"], in: project)

        func config(_ key: String, default value: String) async throws -> String {
            let output = try await git.run(["config", "--get", key], in: project)
            let found = output.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            return output.status == 0 && !found.isEmpty ? found : value
        }
        let remote = try await config("branch.\(before.branch).remote", default: "origin")
        // O endereço conferido, não o apelido, que poderia mudar no caminho.
        guard let destination = before.destination else { throw Refusal.noRemote }
        let ref = try await config("branch.\(before.branch).merge", default: "refs/heads/\(before.branch)")

        try await git.check(["tag", "-a", tag, "-m", message, head], in: project)
        let pushed = try await git.run(
            [
                "push", "--atomic", "--no-follow-tags", destination,
                "\(head):\(ref)", "refs/tags/\(tag):refs/tags/\(tag)",
            ], in: project)
        guard pushed.status == 0 else {
            // Nada chegou ao remoto; sem a tag local, dá para tentar de novo.
            _ = try await git.run(["tag", "-d", tag], in: project)
            throw Refusal.failed(SessionSaver.explain(pushed))
        }
        let tracking = "refs/remotes/\(remote)/\(ref.replacingOccurrences(of: "refs/heads/", with: ""))"
        _ = try await git.run(["update-ref", tracking, head], in: project)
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
