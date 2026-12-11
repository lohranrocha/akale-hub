import Foundation

/// Excluir um projeto: a pasta vai para a Lixeira, nunca é apagada. O GitHub não é tocado.
public struct ProjectRemoval: Sendable {
    public struct Refusal: Error, Equatable, LocalizedError {
        public var errorDescription: String? { "Só dá para excluir uma pasta de dentro de projetos/." }
    }

    private let root: URL
    private let git: Git

    public init(root: URL, git: Git = Git()) {
        self.root = root
        self.git = git
    }

    /// O que se perderia se a Lixeira fosse esvaziada: o que não está no GitHub.
    public func atRisk(_ project: ProjectSummary) async -> [String] {
        guard project.isGitRepo else { return ["Sem git: nada deste projeto está guardado em outro lugar."] }
        guard let summary = try? await SessionSaver(git: git).summary(project.url) else {
            return ["Não deu para conferir o que ainda não foi salvo."]
        }
        var result: [String] = []
        let remotes = try? await git.run(["remote"], in: project.url)
        if remotes?.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false {
            result.append("Sem repositório no GitHub: a única cópia é a deste Mac.")
        } else if summary.pendingCommits > 0 {
            result.append("Versões ainda não enviadas ao GitHub: \(summary.pendingCommits).")
        }
        if summary.changed > 0 { result.append("Arquivos alterados e não salvos: \(summary.changed).") }
        return result
    }

    /// `trash` existe para os testes não encherem a Lixeira de verdade.
    public func remove(
        _ project: URL, trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    ) throws {
        let folder = root.appending(path: "projetos").standardizedFileURL.pathComponents
        let target = project.standardizedFileURL.pathComponents
        // Exatamente um nível abaixo de projetos/: nem a própria pasta, nem algo de fora.
        guard target.count == folder.count + 1, Array(target.prefix(folder.count)) == folder, target.last != "..",
              target.last?.hasPrefix(".") == false
        else { throw Refusal() }
        try trash(project)
    }
}
