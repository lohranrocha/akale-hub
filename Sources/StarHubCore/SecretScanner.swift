import Foundation

/// Reconhece o que não deveria ir para o GitHub, pelo nome do arquivo e pelo conteúdo.
/// É uma rede de proteção, não uma garantia: só formatos conhecidos são reconhecidos.
public enum SecretScanner {
    public static func isSecretName(_ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent.lowercased()
        if name == ".env" || (name.hasPrefix(".env.") && name != ".env.example") { return true }
        let exact = [
            "credentials", "credentials.json", ".npmrc", ".netrc", ".pypirc", ".pgpass", ".htpasswd",
            "id_rsa", "id_dsa", "id_ecdsa", "id_ed25519",
        ]
        let endings = [".pem", ".key", ".p8", ".p12", ".pfx", ".keystore", ".jks", ".ovpn", ".kdbx"]
        return exact.contains(name) || endings.contains(where: name.hasSuffix)
            || (name.hasPrefix("service-account") && name.hasSuffix(".json"))
    }

    public static func hasSecretContent(_ text: String) -> Bool {
        let patterns: [Regex<Substring>] = [
            /-----BEGIN [A-Z ]*PRIVATE KEY(?: BLOCK)?-----/,
            /gh[pousr]_[A-Za-z0-9]{36}/,
            /github_pat_[A-Za-z0-9_]{22,}/,
            /sk-(?:ant-|proj-)?[A-Za-z0-9_-]{32,}/,
            /AKIA[0-9A-Z]{16}/,
            /AIza[0-9A-Za-z_-]{35}/,
            /xox[abprs]-[0-9A-Za-z-]{20,}/,
            /(?:sk|rk)_live_[0-9A-Za-z]{24,}/,
        ]
        return patterns.contains { text.contains($0) }
    }
}
