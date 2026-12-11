import Foundation

public struct EditedFile: Equatable, Sendable {
    public let name: String
    public let content: String

    public init(name: String, content: String) {
        self.name = name
        self.content = content
    }
}

public enum ContextSaveError: Error, Equatable {
    /// `contexto.md` mudou em disco depois de lido.
    case conflict
    /// Gerados editados à mão; nada foi gravado.
    case generatedEdited([EditedFile])
    case writeFailed(String)
}

/// Leitura e gravação do `hub/contexto.md` de um projeto.
public enum ProjectContext {
    private static func url(_ project: URL) -> URL { project.appending(path: "hub/contexto.md") }

    private static func normalized(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n")
    }

    /// `nil` se o arquivo não existe ou não é texto UTF-8.
    public static func read(_ project: URL) -> String? {
        ProjectFiles.read("hub/contexto.md", in: project).map(normalized)
    }

    /// `CLAUDE.md` ou `AGENTS.md` não batem com o contexto atual (uma IA o alterou, por exemplo).
    public static func generatedOutOfDate(_ project: URL) -> Bool {
        guard let context = read(project) else { return false }
        // Só o corpo conta: o texto do cabeçalho pode mudar de uma versão do app para outra.
        func body(_ text: String) -> Substring { text.drop { $0 != "\n" } }
        return ContextFiles.generate(from: context).contains { name, content in
            guard let current = ProjectFiles.read(name, in: project).map(normalized) else { return true }
            return body(current) != body(content)
        }
    }

    /// `original` é o texto lido antes de editar; confere tudo antes de gravar qualquer coisa.
    public static func save(_ text: String, original: String, in project: URL, overwriteEdited: Bool = false) throws(ContextSaveError) {
        guard read(project) == original else { throw .conflict }
        if !overwriteEdited {
            let edited = ContextFiles.names.compactMap { name -> EditedFile? in
                let file = project.appending(path: name)
                guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return nil }
                // Ilegível também conta como editado: não se apaga o que não dá para mostrar.
                let content = ProjectFiles.read(name, in: project) ?? ""
                return ContextFiles.isUntouched(content) ? nil : EditedFile(name: name, content: content)
            }
            if !edited.isEmpty { throw .generatedEdited(edited) }
        }

        let context = normalized(text)
        func write(_ content: String, _ file: URL, _ name: String) throws(ContextSaveError) {
            do { try Data(content.utf8).write(to: file, options: .atomic) } catch { throw .writeFailed(name) }
        }
        // O contexto por último: se um gerado falhar, ele não muda e salvar de novo resolve.
        for (name, content) in ContextFiles.generate(from: context).sorted(by: { $0.key < $1.key }) {
            try write(content, project.appending(path: name), name)
        }
        try write(context, url(project), "hub/contexto.md")
    }
}

extension ContextFiles {
    /// O corpo ainda bate com o hash do cabeçalho.
    public static func isUntouched(_ content: String) -> Bool {
        let text = content.replacingOccurrences(of: "\r\n", with: "\n")
        guard let newline = text.firstIndex(of: "\n"),
              let match = text[..<newline].firstMatch(of: /^<!-- Gerado .*sha256:([0-9a-f]{64})/)
        else { return false }
        return hash(String(text[text.index(after: newline)...])) == match.1
    }
}
