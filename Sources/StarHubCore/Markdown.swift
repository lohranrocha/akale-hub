import Foundation

/// O Markdown dos arquivos `hub/`, em blocos para a tela. O estilo dentro da linha fica com o sistema.
public enum Markdown {
    public enum Block: Equatable, Sendable {
        case heading(level: Int, text: String)
        case paragraph(String)
        case item(Item)
        case code(String)
        case quote(String)
        case table(header: [String], rows: [[String]])
        case rule
    }

    public struct Item: Equatable, Sendable {
        public enum Marker: Equatable, Sendable {
            case bullet
            case number(String)
            case task(done: Bool)
        }

        public let depth: Int
        public let marker: Marker
        public let text: String

        public init(depth: Int, marker: Marker, text: String) {
            self.depth = depth
            self.marker = marker
            self.text = text
        }
    }

    public static func parse(_ source: String) -> [Block] {
        var blocks: [Block] = []
        var paragraph: [String] = []
        var lines = source.replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false).map(String.init)[...]

        func flush() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: " "))) }
            paragraph = []
        }

        while let line = lines.popFirst() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                flush()
            } else if trimmed.hasPrefix("<!--") {
                // Comentários, como o cabeçalho dos arquivos gerados, não aparecem.
                flush()
                var current = trimmed
                while !current.contains("-->"), let next = lines.popFirst() { current = next }
            } else if trimmed.hasPrefix("```") {
                flush()
                var code: [String] = []
                while let next = lines.popFirst(), !next.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    code.append(next)
                }
                blocks.append(.code(code.joined(separator: "\n")))
            } else if let match = trimmed.wholeMatch(of: /(#{1,6})\s+(.*)/) {
                flush()
                blocks.append(.heading(level: match.1.count, text: String(match.2)))
            } else if trimmed.wholeMatch(of: /(-{3,}|\*{3,}|_{3,})/) != nil {
                flush()
                blocks.append(.rule)
            } else if trimmed.hasPrefix(">") {
                flush()
                var quoted = [trimmed]
                while let next = lines.first?.trimmingCharacters(in: .whitespaces), next.hasPrefix(">") {
                    quoted.append(next)
                    lines.removeFirst()
                }
                let text = quoted.map { $0.dropFirst().trimmingCharacters(in: .whitespaces) }
                blocks.append(.quote(text.joined(separator: " ")))
            } else if trimmed.hasPrefix("|") {
                flush()
                var rows = [cells(trimmed)]
                while let next = lines.first?.trimmingCharacters(in: .whitespaces), next.hasPrefix("|") {
                    rows.append(cells(next))
                    lines.removeFirst()
                }
                let header = rows.removeFirst()
                // A linha de traços só separa o cabeçalho.
                rows.removeAll { row in row.allSatisfy { $0.wholeMatch(of: /:?-+:?/) != nil } }
                blocks.append(.table(header: header, rows: rows))
            } else if let match = line.wholeMatch(of: /(\s*)([-*+]|\d{1,9}[.)])\s+(.*)/) {
                flush()
                var text = String(match.3)
                var marker: Item.Marker = match.2.first?.isNumber == true ? .number(String(match.2)) : .bullet
                if let task = text.wholeMatch(of: /\[([ xX])\]\s+(.*)/) {
                    marker = .task(done: task.1 != " ")
                    text = String(task.2)
                }
                blocks.append(.item(Item(depth: match.1.count / 2, marker: marker, text: text)))
            } else if paragraph.isEmpty, line.first?.isWhitespace == true, case .item(let item) = blocks.last {
                // Linha recuada continua o item acima.
                blocks[blocks.count - 1] = .item(Item(depth: item.depth, marker: item.marker, text: item.text + " " + trimmed))
            } else {
                paragraph.append(trimmed)
            }
        }
        flush()
        return blocks
    }

    /// Células de uma linha de tabela, respeitando `\|`.
    static func cells(_ line: String) -> [String] {
        let mark = "\u{1}"
        var body = line.replacingOccurrences(of: "\\|", with: mark).dropFirst()
        if body.hasSuffix("|") { body = body.dropLast() }
        return body.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.replacingOccurrences(of: mark, with: "|").trimmingCharacters(in: .whitespaces) }
    }
}
