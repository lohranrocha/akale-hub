import Foundation

/// `<rootDir>/config/config.json`. Campos ausentes usam o padrão.
public struct HubConfig: Equatable, Codable, Sendable {
    public struct Terminal: Equatable, Codable, Sendable {
        public var scrollbackLines = 5000
        public var maxSessions = 6
    }

    public struct Provider: Equatable, Codable, Sendable {
        public var pinnedVersion: String
        /// Caminho do executável, se não estiver no PATH.
        public var command: String?
        public var model: String?
    }

    public var version = 1
    /// As IAs que a pessoa escolheu usar. Sem conexão, o app não consulta nem abre.
    public var connected: [ProviderID] = []
    public var terminal = Terminal()
    public var claude = Provider(pinnedVersion: "2.1.332")
    public var codex = Provider(pinnedVersion: "0.174.0")
    public var gemini = Provider(pinnedVersion: "1.5.27", model: "gemini-4-neon-high")

    public init() {}

    public subscript(id: ProviderID) -> Provider {
        switch id {
        case .claude: claude
        case .codex: codex
        case .gemini: gemini
        }
    }
}

public struct ConfigError: Error, Equatable, Sendable {
    public let message: String
}

extension HubConfig {
    public static func fileURL(in root: URL) -> URL {
        root.appending(path: "config/config.json", directoryHint: .notDirectory)
    }

    /// Grava a configuração. Um arquivo inválido não é sobrescrito.
    public func save(root: URL) throws(ConfigError) {
        let url = Self.fileURL(in: root)
        if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) { _ = try Self.load(root: root) }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(self).write(to: url, options: .atomic)
        } catch {
            throw ConfigError(message: "Não foi possível gravar o config.json: \(error.localizedDescription)")
        }
    }

    /// Lê o `config.json`, criando-o se não existir. Arquivo inválido nunca é sobrescrito.
    public static func load(root: URL) throws(ConfigError) -> HubConfig {
        let url = fileURL(in: root)
        do {
            if !FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
                let config = HubConfig()
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                try encoder.encode(config).write(to: url, options: .atomic)
                return config
            }
            return try parse(Data(contentsOf: url))
        } catch let error as ConfigError {
            throw error
        } catch {
            throw ConfigError(message: "Não foi possível ler ou criar o config.json: \(error.localizedDescription)")
        }
    }

    static func parse(_ data: Data) throws(ConfigError) -> HubConfig {
        // Mescla o arquivo sobre os padrões, para que um arquivo parcial valha.
        let config: HubConfig
        do {
            guard let user = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let base = try JSONSerialization.jsonObject(with: JSONEncoder().encode(HubConfig())) as? [String: Any]
            else { throw ConfigError(message: "config.json inválido: o conteúdo precisa ser um objeto.") }
            let merged = try JSONSerialization.data(withJSONObject: merge(base, user))
            config = try JSONDecoder().decode(HubConfig.self, from: merged)
        } catch let error as ConfigError {
            throw error
        } catch DecodingError.typeMismatch(_, let context), DecodingError.valueNotFound(_, let context) {
            let field = context.codingPath.map(\.stringValue).joined(separator: ".")
            throw ConfigError(message: "config.json inválido no campo \"\(field)\".")
        } catch {
            throw ConfigError(message: "config.json inválido: não é um JSON que dê para ler.")
        }
        try config.validate()
        return config
    }

    private static func merge(_ base: [String: Any], _ user: [String: Any]) -> [String: Any] {
        base.merging(user) { old, new in
            guard let old = old as? [String: Any], let new = new as? [String: Any] else { return new }
            return merge(old, new)
        }
    }

    private func validate() throws(ConfigError) {
        func require(_ condition: Bool, _ field: String) throws(ConfigError) {
            if !condition { throw ConfigError(message: "config.json inválido no campo \"\(field)\".") }
        }
        try require(version == 1, "version")
        try require((100...100_000).contains(terminal.scrollbackLines), "terminal.scrollbackLines")
        try require((1...20).contains(terminal.maxSessions), "terminal.maxSessions")
        try require(gemini.model?.hasPrefix("gemini-") == true, "gemini.model")
    }
}
