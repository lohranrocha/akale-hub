import AppKit
import SwiftTerm
import SwiftUI

/// Mostra o terminal da sessão escolhida. Os outros saem da tela sem mudar de tamanho.
struct TerminalContainer: NSViewRepresentable {
    let terminal: LocalProcessTerminalView
    /// Com a tela dividida, só um dos dois recebe o teclado ao aparecer.
    var focused = true

    func makeNSView(context: Context) -> Host { Host() }

    func updateNSView(_ host: Host, context: Context) { host.show(terminal, focused: focused) }

    final class Host: NSView {
        private weak var terminal: NSView?

        func show(_ view: NSView, focused: Bool) {
            guard view !== terminal || view.superview !== self else { return }
            subviews.forEach { $0.removeFromSuperview() }
            terminal = view
            addSubview(view)
            needsLayout = true
            guard focused else { return }
            Task { @MainActor [weak view] in
                if let view { view.window?.makeFirstResponder(view) }
            }
        }

        override func layout() {
            super.layout()
            let area = bounds.insetBy(dx: 8, dy: 4)
            // O terminal pode ter ido para o outro lado da tela dividida.
            if area.width > 0, area.height > 0, terminal?.superview === self { terminal?.frame = area }
        }
    }
}
