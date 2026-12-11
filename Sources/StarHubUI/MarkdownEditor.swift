import AppKit
import SwiftUI

/// Texto puro: sem aspas curvas, travessões ou correções que estragariam o Markdown.
struct MarkdownEditor: NSViewRepresentable {
    @Binding var text: String

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        guard let view = scroll.documentView as? NSTextView else { return scroll }
        view.delegate = context.coordinator
        view.isRichText = false
        view.allowsUndo = true
        view.usesFindBar = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.smartInsertDeleteEnabled = false
        view.font = NSFont(name: "Menlo", size: 12.5) ?? .monospacedSystemFont(ofSize: 12.5, weight: .regular)
        view.textColor = NSColor(Theme.text)
        view.insertionPointColor = NSColor(Theme.text)
        view.backgroundColor = NSColor(Theme.background)
        scroll.backgroundColor = NSColor(Theme.background)
        view.textContainerInset = NSSize(width: 12, height: 12)
        view.string = text
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.text = $text
        guard let view = scroll.documentView as? NSTextView, view.string != text else { return }
        view.string = text
        // Desfazer não pode trazer de volta o texto de outro arquivo.
        view.undoManager?.removeAllActions()
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>

        init(text: Binding<String>) { self.text = text }

        func textDidChange(_ notification: Notification) {
            if let view = notification.object as? NSTextView { text.wrappedValue = view.string }
        }
    }
}
