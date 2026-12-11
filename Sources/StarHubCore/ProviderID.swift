/// A IA, não a CLI: `gemini` abre o Antigravity CLI (`agy`).
public enum ProviderID: String, CaseIterable, Codable, Sendable {
    case claude, codex, gemini

    public var displayName: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .gemini: "Gemini (Antigravity CLI)"
        }
    }

    public var executableName: String {
        switch self {
        case .claude: "claude"
        case .codex: "codex"
        case .gemini: "agy"
        }
    }
}
