import Foundation

/// Leitura dos arquivos de um projeto, que pode ter vindo de fora ou sido alterado por uma IA.
public enum ProjectFiles {
    /// Um `contexto.md` ou backlog maior que isto não é um arquivo desses.
    public static let sizeLimit = 2_000_000

    /// `nil` se não existe, não é UTF-8, é grande demais ou **aponta para fora do projeto**:
    /// um atalho para uma chave privada faria o conteúdo dela ir parar no GitHub.
    public static func read(_ path: String, in project: URL) -> String? {
        let root = SyncedFolder.realPath(project)
        let file = SyncedFolder.realPath(project.appending(path: path))
        guard file.hasPrefix(root.hasSuffix("/") ? root : root + "/") else { return nil }
        let url = URL(filePath: file)
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
              values.isRegularFile == true, (values.fileSize ?? 0) <= sizeLimit
        else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }
}
