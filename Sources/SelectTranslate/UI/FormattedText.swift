import SwiftUI

/// Hiển thị `RichText`: Markdown thành chữ có định dạng, text thuần giữ nguyên.
struct FormattedText: View {
    let content: RichText

    init(_ content: RichText) { self.content = content }

    var body: some View {
        if content.isMarkdown {
            MarkdownBlocks(blocks: Markdown.blocks(content.text))
        } else {
            Text(content.text)
        }
    }
}

private struct MarkdownBlocks: View {
    let blocks: [Markdown.Block]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                view(for: block)
            }
        }
    }

    @ViewBuilder
    private func view(for block: Markdown.Block) -> some View {
        switch block {
        case .text(let text):
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { inline(trimmed) }
        case .heading(let level, let text):
            inline(text).font(level <= 2 ? .title3.bold() : .headline)
        case .list(let items):
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(item.number.map { "\($0)." } ?? "•")
                        inline(item.text)
                    }
                    .padding(.leading, CGFloat(item.level) * 16)
                }
            }
        case .quote(let inner):
            // AnyView: view đệ quy không thể có kiểu opaque.
            AnyView(MarkdownBlocks(blocks: inner))
                .padding(.leading, 10)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(Color.secondary.opacity(0.5))
                        .frame(width: 3)
                }
        case .code(let code):
            Text(code)
                .monospaced()
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    private func inline(_ markdown: String) -> Text {
        var attributed = Markdown.inline(markdown)
        for run in attributed.runs where run.inlinePresentationIntent?.contains(.code) == true {
            attributed[run.range].backgroundColor = Color.primary.opacity(0.1)
        }
        return Text(attributed)
    }
}
