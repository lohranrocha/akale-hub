import Foundation

/// As tarefas das tabelas de `hub/backlog.md`, para o Quadro. Só leitura.
public struct BacklogTask: Equatable, Identifiable, Sendable {
    public enum Status: String, CaseIterable, Sendable {
        case todo = "A fazer", doing = "Em andamento", review = "Em revisão", blocked = "Bloqueada", done = "Feita"

        init?(_ text: String) {
            let text = text.lowercased()
            // "bloqueada (cota)" e "a fazer (briefing…)" valem pelo começo.
            let known: [(String, Status)] = [
                ("a fazer", .todo), ("em andamento", .doing), ("revisão", .review), ("em revisão", .review),
                ("bloqueada", .blocked), ("feita", .done),
            ]
            guard let match = known.first(where: { text.hasPrefix($0.0) }) else { return nil }
            self = match.1
        }
    }

    public let id: String
    public let title: String
    public let owner: String
    public let reason: String
    public let acceptance: String
    public let status: Status
    /// Título da seção em que a tabela está.
    public let section: String

    /// A IA responsável, se a coluna citar uma.
    public var provider: ProviderID? {
        let text = owner.lowercased()
        return ProviderID.allCases.first { text.contains($0.rawValue) }
    }
}

public enum Backlog {
    /// Aceita qualquer ordem de colunas; exige "Tarefa" e "Status".
    public static func parse(_ markdown: String) -> [BacklogTask] {
        var tasks: [BacklogTask] = []
        var section = ""
        var columns: [String: Int] = [:]

        for line in markdown.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.hasPrefix("#") {
                section = line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
            }
            guard line.hasPrefix("|") else {
                columns = [:]
                continue
            }
            let cells = Markdown.cells(line)
            if columns.isEmpty {
                let names = cells.map { $0.lowercased() }
                if names.contains("tarefa"), names.contains("status") {
                    columns = Dictionary(names.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
                }
                continue
            }
            func cell(_ name: String) -> String {
                columns[name].flatMap { $0 < cells.count ? cells[$0] : nil } ?? ""
            }
            // A linha de traços do Markdown não tem status válido.
            guard let status = BacklogTask.Status(cell("status")), !cell("tarefa").isEmpty else { continue }
            tasks.append(BacklogTask(
                id: cell("id").isEmpty ? "\(tasks.count + 1)" : cell("id"), title: cell("tarefa"), owner: cell("ia"),
                reason: cell("motivo"), acceptance: cell("aceite"), status: status, section: section))
        }
        return tasks
    }
}
