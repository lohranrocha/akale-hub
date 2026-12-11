import AppKit
import StarHubCore
import SwiftUI

/// Markdown formatado, para ler.
struct MarkdownView: View {
    let text: String

    var body: some View {
        let blocks = Markdown.parse(text)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 9) {
                ForEach(blocks.indices, id: \.self) { view(for: blocks[$0]) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
        }
        .textSelection(.enabled)
        .background(Theme.background)
        // Os arquivos são escritos também pelas IAs: só links da web abrem.
        .environment(\.openURL, OpenURLAction { url in
            ["http", "https"].contains(url.scheme?.lowercased()) ? .systemAction : .discarded
        })
    }

    @ViewBuilder
    private func view(for block: Markdown.Block) -> some View {
        switch block {
        case .heading(let level, let text):
            VStack(alignment: .leading, spacing: 5) {
                inline(text).font(.system(size: [18, 14.5, 13][min(level, 3) - 1], weight: .semibold))
                if level <= 2 { Hairline() }
            }
            .padding(.top, level == 1 ? 0 : 8)
        case .paragraph(let text):
            inline(text)
        case .item(let item):
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                marker(item.marker).frame(width: 16, alignment: .trailing)
                inline(item.text)
            }
            .padding(.leading, CGFloat(item.depth) * 18)
        case .code(let code):
            ScrollView(.horizontal) {
                Text(code).font(Theme.mono).padding(10)
            }
            .background(Theme.surface, in: .rect(cornerRadius: 7))
        case .quote(let text):
            inline(text)
                .foregroundStyle(Theme.muted)
                .padding(.leading, 11)
                .overlay(alignment: .leading) { Theme.accent.opacity(0.5).frame(width: 3) }
        case .table(let header, let rows):
            // Com muitas colunas, cada linha vira um cartão: no painel não cabe lado a lado.
            if header.count > 3 {
                ForEach(rows.indices, id: \.self) { card(header, rows[$0]) }
            } else {
                grid(header, rows)
            }
        case .rule:
            Hairline()
        }
    }

    private func inline(_ text: String) -> some View {
        Text(Self.styled(text)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
    }

    /// Negrito, itálico, código e links dentro de uma linha.
    static func styled(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }

    @ViewBuilder
    private func marker(_ marker: Markdown.Item.Marker) -> some View {
        switch marker {
        case .bullet: Text("•").foregroundStyle(Theme.accent)
        case .number(let number): Text(number).monospacedDigit().foregroundStyle(Theme.muted)
        case .task(let done):
            Image(systemName: done ? "checkmark.square.fill" : "square")
                .foregroundStyle(done ? Theme.success : Theme.muted)
        }
    }

    private func grid(_ header: [String], _ rows: [[String]]) -> some View {
        Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 7) {
            GridRow {
                ForEach(header.indices, id: \.self) { inline(header[$0]).font(.system(size: 11.5, weight: .semibold)) }
            }
            .foregroundStyle(Theme.muted)
            ForEach(rows.indices, id: \.self) { row in
                Hairline().gridCellColumns(max(header.count, 1))
                GridRow {
                    ForEach(header.indices, id: \.self) { column in
                        inline(column < rows[row].count ? rows[row][column] : "")
                    }
                }
            }
        }
        .padding(10)
        .background(Theme.surface, in: .rect(cornerRadius: 8))
    }

    private func card(_ header: [String], _ row: [String]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(header.indices, id: \.self) { column in
                if column < row.count, !row[column].isEmpty {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(header[column]).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Theme.subtle)
                        inline(row[column])
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Theme.surface, in: .rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).stroke(Theme.border) }
    }
}

/// A borda esquerda do painel, para alargar ou estreitar.
struct ResizeHandle: View {
    @Binding var width: Double
    @State private var start: Double?

    var body: some View {
        Hairline(vertical: true)
            .overlay {
                Color.clear
                    .frame(width: 9)
                    .contentShape(.rect)
                    .pointerStyle(.columnResize)
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { value in
                                let base = start ?? width
                                start = base
                                width = min(max(base - value.translation.width, 300), 720)
                            }
                            .onEnded { _ in start = nil })
            }
            .zIndex(1)
    }
}
