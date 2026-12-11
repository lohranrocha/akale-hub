import Foundation

/// Onde fica a pasta raiz do Akale Hub (docs/arquitetura.md, seção 2).
public struct RootLocation: Equatable, Sendable {
    public enum Source: Equatable, Sendable {
        case environment, preferences, standard
    }

    public static let environmentKey = "STARHUB_ROOT"
    public static let preferencesKey = "rootDir"

    public let url: URL
    public let source: Source

    /// `STARHUB_ROOT` vence a escolha dos Ajustes, que vence `~/AkaleHub`.
    public static func resolve(environment: [String: String], preference: String?, home: URL) -> RootLocation {
        if let url = absoluteURL(environment[environmentKey], home: home) {
            return RootLocation(url: url, source: .environment)
        }
        if let url = absoluteURL(preference, home: home) {
            return RootLocation(url: url, source: .preferences)
        }
        // Quem já usava o nome antigo continua na pasta que tem: nada é movido.
        func folder(_ name: String) -> URL { home.appending(path: name, directoryHint: .isDirectory) }
        func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) }
        let url = !exists(folder("AkaleHub")) && exists(folder("StarHub")) ? folder("StarHub") : folder("AkaleHub")
        return RootLocation(url: url, source: .standard)
    }

    /// Aceita `~` e caminho absoluto; caminho relativo é ignorado.
    private static func absoluteURL(_ path: String?, home: URL) -> URL? {
        guard let path, !path.isEmpty else { return nil }
        if path == "~" { return home }
        if path.hasPrefix("~/") {
            return home.appending(path: String(path.dropFirst(2)), directoryHint: .isDirectory)
        }
        guard path.hasPrefix("/") else { return nil }
        return URL(filePath: path, directoryHint: .isDirectory)
    }
}
