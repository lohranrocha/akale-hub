import StarHubCore
import SwiftUI

/// Cores, fontes e componentes básicos.
enum Theme {
    static let background = Color(hex: 0x0E0F12)
    static let chrome = Color(hex: 0x131418)
    static let surface = Color(hex: 0x191B22)
    static let elevated = Color(hex: 0x22252E)
    static let border = Color.white.opacity(0.07)
    static let borderStrong = Color.white.opacity(0.13)
    static let text = Color(hex: 0xECEEF2)
    static let muted = Color(hex: 0x8E94A5)
    static let subtle = Color(hex: 0x5E6475)
    static let accent = Color(hex: 0xFFB000)
    static let accentSoft = accent.opacity(0.16)
    /// Botão principal, de cima para baixo, e o que se escreve sobre ele.
    static let accentTop = Color(hex: 0xFFBA1F)
    static let accentBottom = Color(hex: 0xF5A300)
    static let onAccent = Color(hex: 0x14100A)
    static let badge = Color(hex: 0xFFB000)
    static let success = Color(hex: 0x34D399)
    static let warning = Color(hex: 0xFDE68A)
    static let danger = Color(hex: 0xF87171)
    static let claude = Color(hex: 0xE07A5F)
    static let codex = Color(hex: 0x60A5FA)
    static let gemini = Color(hex: 0x34D399)

    static let ui = Font.system(size: 12.5)
    static let small = Font.system(size: 11)
    static let mono = Font.custom("Menlo", size: 11)

    static func color(of provider: ProviderID) -> Color {
        switch provider {
        case .claude: claude
        case .codex: codex
        case .gemini: gemini
        }
    }

    static func color(of kind: SessionKind) -> Color {
        switch kind {
        case .ai(let id): color(of: id)
        case .shell: muted
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

/// Emblema quadrado de cada IA.
struct Emblem: View {
    let kind: SessionKind
    var size: CGFloat = 16

    private var symbol: String {
        switch kind {
        case .ai(.claude): "asterisk"
        case .ai(.codex): "circle"
        case .ai(.gemini): "sparkle"
        case .shell: "chevron.right"
        }
    }

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.55, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Theme.color(of: kind).gradient, in: .rect(cornerRadius: size * 0.3))
    }
}

/// Botão secundário; `prominent` é a ação principal da tela.
struct HubButtonStyle: ButtonStyle {
    var prominent = false
    var active = false
    var tint: Color?
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(tint ?? (prominent ? Theme.onAccent : active ? Theme.accent : Theme.text))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background {
                let shape = RoundedRectangle(cornerRadius: 7)
                if prominent {
                    shape.fill(LinearGradient(
                        colors: [Theme.accentTop, Theme.accentBottom], startPoint: .top, endPoint: .bottom))
                } else {
                    shape.fill(active ? Theme.accentSoft : Theme.elevated)
                    shape.stroke(active ? Theme.accent.opacity(0.35) : Theme.border)
                }
            }
            .opacity(!enabled ? 0.4 : configuration.isPressed ? 0.75 : 1)
            .contentShape(.rect)
    }
}

struct Hairline: View {
    var vertical = false
    var body: some View {
        Theme.border.frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
    }
}
