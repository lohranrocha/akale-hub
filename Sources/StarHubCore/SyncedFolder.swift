import Foundation

/// Detecta a pasta raiz dentro de uma pasta que um serviço de nuvem sincroniza.
public enum SyncedFolder {
    private static let candidates: [(path: String, service: String)] = [
        ("Library/Mobile Documents", "iCloud Drive"),
        ("Library/CloudStorage", "um serviço de nuvem (OneDrive, Google Drive ou Dropbox)"),
        ("Dropbox", "Dropbox"),
        ("OneDrive", "OneDrive"),
        ("Google Drive", "Google Drive"),
        ("Desktop", "Mesa, que pode estar no iCloud"),
        ("Documents", "Documentos, que pode estar no iCloud"),
    ]

    /// Nome do serviço, ou `nil` se a pasta não parece sincronizada. Não abre as pastas comparadas.
    public static func service(containing root: URL, home: URL) -> String? {
        let target = components(of: realPath(root))
        let homeComponents = components(of: realPath(home))
        return candidates.first { candidate in
            let prefix = homeComponents + candidate.path.lowercased().split(separator: "/").map(String.init)
            return target.starts(with: prefix)
        }?.service
    }

    /// Resolve atalhos do trecho que existe; o resto do caminho é mantido.
    static func realPath(_ url: URL) -> String {
        var existing = url.standardizedFileURL.path(percentEncoded: false)
        var missing: [String] = []
        while existing != "/" {
            if let resolved = realpath(existing, nil) {
                defer { free(resolved) }
                return missing.reversed().reduce(String(cString: resolved)) { ($0 as NSString).appendingPathComponent($1) }
            }
            missing.append((existing as NSString).lastPathComponent)
            existing = (existing as NSString).deletingLastPathComponent
        }
        return url.path(percentEncoded: false)
    }

    // O disco do Mac, por padrão, não diferencia maiúsculas.
    private static func components(of path: String) -> [String] {
        path.lowercased().split(separator: "/").map(String.init)
    }
}
