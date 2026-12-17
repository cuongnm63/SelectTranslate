import Foundation

/// Tập con Markdown dùng để giữ định dạng: heading, list lồng nhau, quote, code block và inline.
/// Xuống dòng được giữ nguyên (không gộp dòng như CommonMark).
enum Markdown {
    struct ListItem: Equatable {
        var level: Int
        /// nil = bullet.
        var number: Int?
        var text: String
    }

    indirect enum Block: Equatable {
        case text(String)
        case heading(level: Int, text: String)
        case list([ListItem])
        case quote([Block])
        case code(String)
    }

    // MARK: - Parse

    static func blocks(_ markdown: String) -> [Block] {
        let lines = markdown.components(separatedBy: "\n")
        var blocks: [Block] = []
        var textLines: [String] = []
        var i = 0

        func flushText() {
            if !textLines.isEmpty { blocks.append(.text(textLines.joined(separator: "\n"))) }
            textLines = []
        }

        while i < lines.count {
            let line = lines[i]
            if let fence = openingFence(line) {
                flushText()
                var code: [String] = []
                i += 1
                while i < lines.count, !isClosingFence(lines[i], fence.marker) {
                    code.append(dropIndent(lines[i], upTo: fence.indent))
                    i += 1
                }
                i += 1
                blocks.append(.code(code.joined(separator: "\n")))
            } else if quoteContent(line) != nil {
                flushText()
                var inner: [String] = []
                while i < lines.count, let content = quoteContent(lines[i]) {
                    inner.append(content)
                    i += 1
                }
                blocks.append(.quote(self.blocks(inner.joined(separator: "\n"))))
            } else if let heading = heading(line) {
                flushText()
                blocks.append(heading)
                i += 1
            } else if listMarker(line) != nil {
                flushText()
                blocks.append(.list(parseList(lines, &i)))
            } else {
                textLines.append(line)
                i += 1
            }
        }
        flushText()
        return blocks
    }

    private static func parseList(_ lines: [String], _ i: inout Int) -> [ListItem] {
        var items: [ListItem] = []
        var indents: [Int] = []
        while i < lines.count {
            let line = lines[i]
            if let marker = listMarker(line) {
                while let last = indents.last, marker.indent < last { indents.removeLast() }
                if indents.last.map({ marker.indent >= $0 + 2 }) ?? true { indents.append(marker.indent) }
                items.append(ListItem(level: indents.count - 1, number: marker.number, text: marker.text))
            } else if line.hasPrefix("  "), !isBlank(line), openingFence(line) == nil {
                items[items.count - 1].text += "\n" + line.trimmingCharacters(in: .whitespaces)
            } else if isBlank(line), i + 1 < lines.count, listMarker(lines[i + 1]) != nil {
                // Model hay chèn dòng trống giữa các mục → vẫn là cùng một list.
            } else {
                break
            }
            i += 1
        }
        return items
    }

    private static func isBlank(_ line: String) -> Bool {
        line.allSatisfy(\.isWhitespace)
    }

    private static func indent(of line: String) -> Int {
        line.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
    }

    private static func listMarker(_ line: String) -> (indent: Int, number: Int?, text: String)? {
        let body = line.drop { $0 == " " || $0 == "\t" }
        guard let space = body.firstIndex(where: { $0 == " " || $0 == "\t" }) else { return nil }
        let marker = body[..<space]
        let text = body[space...].trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        if marker == "-" || marker == "*" || marker == "+" { return (indent(of: line), nil, text) }
        guard let last = marker.last, last == "." || last == ")",
              marker.count <= 4, marker.dropLast().allSatisfy({ $0.isASCII && $0.isNumber }),
              let number = Int(marker.dropLast())
        else { return nil }
        return (indent(of: line), number, text)
    }

    private static func heading(_ line: String) -> Block? {
        let level = line.prefix { $0 == "#" }.count
        guard (1...6).contains(level), line.dropFirst(level).first == " " else { return nil }
        return .heading(level: level, text: line.dropFirst(level).trimmingCharacters(in: .whitespaces))
    }

    private static func quoteContent(_ line: String) -> String? {
        let body = line.drop { $0 == " " }
        guard body.first == ">" else { return nil }
        let rest = body.dropFirst()
        return String(rest.first == " " ? rest.dropFirst() : rest)
    }

    private static func openingFence(_ line: String) -> (marker: String, indent: Int)? {
        let body = line.drop { $0 == " " }
        let ticks = body.prefix { $0 == "`" }
        guard ticks.count >= 3, !body.dropFirst(ticks.count).contains("`") else { return nil }
        return (String(ticks), line.count - body.count)
    }

    private static func isClosingFence(_ line: String, _ marker: String) -> Bool {
        let body = line.trimmingCharacters(in: .whitespaces)
        return body.hasPrefix(marker) && body.allSatisfy { $0 == "`" }
    }

    private static func dropIndent(_ line: String, upTo count: Int) -> String {
        let spaces = line.prefix(count).prefix { $0 == " " }.count
        return String(line.dropFirst(spaces))
    }

    // MARK: - Inline

    static func inline(_ markdown: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        return (try? AttributedString(markdown: markdown, options: options)) ?? AttributedString(markdown)
    }

    private static func inlinePlain(_ markdown: String) -> String {
        String(inline(markdown).characters)
    }

    private static func inlineHTML(_ markdown: String) -> String {
        let attributed = inline(markdown)
        return attributed.runs.map { run in
            var html = escape(String(attributed[run.range].characters)).replacingOccurrences(of: "\n", with: "<br>")
            let intent = run.inlinePresentationIntent ?? []
            if intent.contains(.code) { html = "<code>\(html)</code>" }
            if intent.contains(.strikethrough) { html = "<s>\(html)</s>" }
            if intent.contains(.emphasized) { html = "<em>\(html)</em>" }
            if intent.contains(.stronglyEmphasized) { html = "<strong>\(html)</strong>" }
            if let link = run.link { html = "<a href=\"\(escape(link.absoluteString))\">\(html)</a>" }
            return html
        }
        .joined()
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    // MARK: - Xuất text thuần

    static func plain(_ markdown: String) -> String {
        plain(blocks(markdown))
    }

    private static func plain(_ blocks: [Block]) -> String {
        blocks.map { block in
            switch block {
            case .text(let text), .heading(_, let text):
                return inlinePlain(text)
            case .code(let code):
                return code
            case .quote(let inner):
                return plain(inner).components(separatedBy: "\n").map { "> " + $0 }.joined(separator: "\n")
            case .list(let items):
                return items.map { item in
                    let pad = String(repeating: "    ", count: item.level)
                    let marker = item.number.map { "\($0). " } ?? "• "
                    let text = inlinePlain(item.text).replacingOccurrences(of: "\n", with: "\n" + pad + "  ")
                    return pad + marker + text
                }
                .joined(separator: "\n")
            }
        }
        .joined(separator: "\n")
    }

    // MARK: - Xuất HTML

    static func html(_ markdown: String) -> String {
        html(blocks(markdown))
    }

    private static func html(_ blocks: [Block]) -> String {
        blocks.map { block in
            switch block {
            case .text(let text):
                // <br> cuối khối không tạo dòng trống, phải thêm một cái nữa.
                let trailing = text.isEmpty || text.hasSuffix("\n") ? "<br>" : ""
                return "<div>\(inlineHTML(text))\(trailing)</div>"
            case .heading(let level, let text):
                // Slack không có heading → <strong> để dán vào vẫn đậm.
                return "<h\(level)><strong>\(inlineHTML(text))</strong></h\(level)>"
            case .code(let code):
                return "<pre>\(escape(code))</pre>"
            case .quote(let inner):
                return "<blockquote>\(html(inner))</blockquote>"
            case .list(let items):
                var index = 0
                return listHTML(items, &index, level: 0)
            }
        }
        .joined()
    }

    private static func listHTML(_ items: [ListItem], _ index: inout Int, level: Int) -> String {
        var html = ""
        while index < items.count, items[index].level >= level {
            let ordered = items[index].number != nil
            let start = items[index].number ?? 1
            html += ordered ? (start == 1 ? "<ol>" : "<ol start=\"\(start)\">") : "<ul>"
            while index < items.count, items[index].level == level, (items[index].number != nil) == ordered {
                html += "<li>" + inlineHTML(items[index].text)
                index += 1
                if index < items.count, items[index].level > level {
                    html += listHTML(items, &index, level: level + 1)
                }
                html += "</li>"
            }
            html += ordered ? "</ol>" : "</ul>"
        }
        return html
    }
}
