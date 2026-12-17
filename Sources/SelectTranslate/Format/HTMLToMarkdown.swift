import Foundation
import libxml2

/// Đổi HTML trên clipboard (Slack, Chrome, Gmail, Notion...) sang Markdown của `Markdown`.
enum HTMLToMarkdown {
    /// nil nếu HTML không có định dạng gì đáng giữ → nơi gọi dùng text thuần.
    static func convert(_ html: String) -> String? {
        let bytes = Array(html.utf8CString)
        let options = HTML_PARSE_RECOVER.rawValue | HTML_PARSE_NOERROR.rawValue
            | HTML_PARSE_NOWARNING.rawValue | HTML_PARSE_NONET.rawValue
        guard let doc = htmlReadMemory(bytes, Int32(bytes.count - 1), nil, "utf-8", Int32(options)) else { return nil }
        defer { xmlFreeDoc(doc) }

        let converter = Converter()
        converter.visitChildren(of: xmlDocGetRootElement(doc), Context())
        converter.endLine()
        let markdown = converter.lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return converter.hasFormatting && !markdown.isEmpty ? markdown : nil
    }

    fileprivate struct Style: Equatable {
        var bold = false
        var italic = false
        var strike = false
        var code = false
        var link: String?
    }

    fileprivate struct Context {
        var style = Style()
        var preservesWhitespace = false
        var listLevel = -1
        var inHeading = false
    }

    fileprivate struct Run {
        var text: String
        var style: Style
    }
}

private final class Converter {
    typealias Node = xmlNodePtr
    typealias Context = HTMLToMarkdown.Context
    typealias Run = HTMLToMarkdown.Run

    private(set) var lines: [String] = []
    private(set) var hasFormatting = false

    private var runs: [Run] = []
    private var quoteDepth = 0
    /// Đầu dòng kế tiếp ("- ", "# "...); dùng một lần rồi đổi sang `continuation`.
    private var marker = ""
    private var continuation = ""
    private var wantsBlankLine = false
    /// Slack tách list lồng nhau thành các list anh em → nhớ số thứ tự theo cấp.
    private var counters: [Int: Int] = [:]

    private static let skippedTags: Set<String> = ["head", "style", "script", "svg", "title", "noscript", "template"]
    private static let blockTags: Set<String> = [
        "div", "section", "article", "header", "footer", "main", "aside", "nav", "figure", "figcaption",
        "address", "dl", "dt", "dd", "table", "tr", "form", "details", "summary"
    ]

    // MARK: - Duyệt cây

    func visitChildren(of node: Node?, _ context: Context) {
        var child = node?.pointee.children
        while let current = child {
            visit(current, context)
            child = current.pointee.next
        }
    }

    private func visit(_ node: Node, _ context: Context) {
        if node.pointee.type == XML_TEXT_NODE || node.pointee.type == XML_CDATA_SECTION_NODE {
            addText(Self.content(node), context)
            return
        }
        guard node.pointee.type == XML_ELEMENT_NODE else { return }

        let tag = Self.name(node)
        if Self.skippedTags.contains(tag) { return }
        var context = context
        applyStyle(tag, node, &context)

        switch tag {
        case "br":
            lineBreak()
        case "img":
            addText(Self.emoji(node), context)
        case "hr":
            endLine()
            addText("---", context)
            endLine()
        case "p":
            paragraph(node, context, spaced: context.listLevel < 0)
        case "h1", "h2", "h3", "h4", "h5", "h6":
            hasFormatting = true
            context.inHeading = true
            endLine()
            marker = String(repeating: "#", count: Int(tag.dropFirst()) ?? 1) + " "
            paragraph(node, context, spaced: true)
            marker = ""
        case "ul", "ol":
            list(node, ordered: tag == "ol", context)
        case "blockquote":
            hasFormatting = true
            endLine()
            quoteDepth += 1
            visitChildren(of: node, context)
            endLine()
            quoteDepth -= 1
        case "pre":
            codeBlock(node)
        case "td", "th":
            tableCell(node, context)
        default:
            if Self.attribute("data-stringify-type", node) == "paragraph-break" {
                endLine()
                emit("")
            } else if Self.blockTags.contains(tag) {
                paragraph(node, context, spaced: false)
            } else {
                visitChildren(of: node, context)
            }
        }
    }

    private func paragraph(_ node: Node, _ context: Context, spaced: Bool) {
        endLine()
        if spaced { wantsBlankLine = !lines.isEmpty }
        visitChildren(of: node, context)
        endLine()
        if spaced { wantsBlankLine = true }
    }

    private func list(_ node: Node, ordered: Bool, _ context: Context) {
        endLine()
        let slackIndent = Self.attribute("data-indent", node).flatMap { Int($0) }
        var context = context
        context.listLevel = slackIndent ?? context.listLevel + 1
        let level = max(0, min(context.listLevel, 8))

        var number = Self.attribute("start", node).flatMap { Int($0) }
            ?? (slackIndent != nil ? (counters[level] ?? 0) + 1 : 1)
        let outer = (marker, continuation)
        var child = node.pointee.children
        while let current = child {
            if Self.name(current) == "li" {
                hasFormatting = true
                let pad = String(repeating: "    ", count: level)
                marker = pad + (ordered ? "\(number). " : "- ")
                continuation = pad + "  "
                var itemContext = context
                applyStyle("li", current, &itemContext)
                visitChildren(of: current, itemContext)
                endLine()
                counters[level] = ordered ? number : nil
                counters = counters.filter { $0.key <= level }
                number += 1
            } else {
                marker = ""
                visit(current, context)
            }
            child = current.pointee.next
        }
        (marker, continuation) = outer
    }

    private func codeBlock(_ node: Node) {
        var code = ""
        func collect(_ node: Node) {
            var child = node.pointee.children
            while let current = child {
                if current.pointee.type == XML_TEXT_NODE {
                    code += Self.content(current)
                } else if Self.name(current) == "br" {
                    code += "\n"
                } else {
                    let isBlock = Self.blockTags.contains(Self.name(current))
                    if isBlock, !code.isEmpty, !code.hasSuffix("\n") { code += "\n" }
                    collect(current)
                }
                child = current.pointee.next
            }
        }
        collect(node)
        code = code.trimmingCharacters(in: .newlines)
        guard !code.isEmpty else { return }

        hasFormatting = true
        endLine()
        let fence = code.contains("```") ? "````" : "```"
        for line in [fence] + code.components(separatedBy: "\n") + [fence] { emit(line) }
    }

    private func tableCell(_ node: Node, _ context: Context) {
        if Self.containsBlock(node) {
            paragraph(node, context, spaced: false)
        } else {
            if !runs.isEmpty { runs.append(Run(text: " | ", style: .init())) }
            visitChildren(of: node, context)
        }
    }

    // MARK: - Kiểu chữ

    private func applyStyle(_ tag: String, _ node: Node, _ context: inout Context) {
        switch tag {
        case "b", "strong": context.style.bold = true
        case "i", "em": context.style.italic = true
        case "s", "strike", "del": context.style.strike = true
        case "code", "tt", "kbd", "samp": context.style.code = true
        case "a": context.style.link = Self.link(node)
        default: break
        }

        // Google Docs bọc mọi thứ trong <b style="font-weight:normal"> và dùng span cho chữ đậm,
        // nên style phải thắng tên thẻ.
        let css = Self.css(node)
        if let weight = css["font-weight"] {
            context.style.bold = weight == "bold" || weight == "bolder" || (Int(weight) ?? 400) >= 600
        }
        if let fontStyle = css["font-style"] { context.style.italic = fontStyle == "italic" }
        if let decoration = css["text-decoration"] ?? css["text-decoration-line"], decoration.contains("line-through") {
            context.style.strike = true
        }
        if let whiteSpace = css["white-space"] {
            context.preservesWhitespace = whiteSpace.hasPrefix("pre") || whiteSpace == "break-spaces"
        }
        if let collapse = css["white-space-collapse"] {
            context.preservesWhitespace = collapse.hasPrefix("preserve") || collapse == "break-spaces"
        }
        if context.inHeading { context.style.bold = false }
    }

    private static func link(_ node: Node) -> String? {
        let type = attribute("data-stringify-type", node)
        let classes = attribute("class", node) ?? ""
        if type == "mention" || classes.contains("c-member_slug") || classes.contains("c-timestamp") { return nil }
        guard let href = attribute("data-stringify-link", node) ?? attribute("href", node) else { return nil }
        let allowed = ["http://", "https://", "mailto:", "tel:"]
        return allowed.contains { href.lowercased().hasPrefix($0) } ? href : nil
    }

    private static func emoji(_ node: Node) -> String {
        if let name = attribute("data-stringify-emoji", node) { return name }
        guard let alt = attribute("alt", node) else { return "" }
        let isShortcode = alt.count > 2 && alt.hasPrefix(":") && alt.hasSuffix(":")
        return alt.count <= 2 || isShortcode ? alt : ""
    }

    // MARK: - Ghi dòng

    private func addText(_ raw: String, _ context: Context) {
        let text = raw
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\u{200B}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
        if context.preservesWhitespace {
            for (index, part) in text.components(separatedBy: "\n").enumerated() {
                if index > 0 { lineBreak() }
                append(part, context.style)
            }
            return
        }
        var collapsed = text.replacingOccurrences(of: "[ \\t\\n\\r]+", with: " ", options: .regularExpression)
        if collapsed.hasPrefix(" "), runs.last?.text.hasSuffix(" ") ?? true { collapsed.removeFirst() }
        append(collapsed, context.style)
    }

    private func append(_ text: String, _ style: HTMLToMarkdown.Style) {
        let text = text.replacingOccurrences(of: "\u{A0}", with: " ")
        guard !text.isEmpty else { return }
        if let last = runs.last, last.style == style {
            runs[runs.count - 1].text += text
        } else {
            runs.append(Run(text: text, style: style))
        }
    }

    private func lineBreak() {
        if runs.allSatisfy({ $0.text.allSatisfy(\.isWhitespace) }) {
            runs = []
            if marker.isEmpty, continuation.isEmpty { counters = [:] }
            emit("")
        } else {
            endLine()
        }
    }

    func endLine() {
        let text = render(runs)
        runs = []
        guard !text.isEmpty else { return }
        if marker.isEmpty, continuation.isEmpty { counters = [:] }
        let escapesStart = marker.isEmpty && (text.hasPrefix("# ") || text.hasPrefix(">"))
        emit((marker.isEmpty ? continuation : marker) + (escapesStart ? "\\" : "") + text)
        marker = ""
    }

    private func emit(_ line: String) {
        let prefix = quoteDepth > 0 ? "> " : ""
        if wantsBlankLine, !line.isEmpty, let last = lines.last, !last.isEmpty, last != ">" {
            lines.append(last.hasPrefix(">") && quoteDepth > 0 ? ">" : "")
        }
        wantsBlankLine = false
        lines.append(line.isEmpty && quoteDepth > 0 ? ">" : prefix + line)
    }

    // MARK: - Inline → Markdown

    private enum Mark: Equatable {
        case link(String), bold, italic, strike

        var opening: String {
            switch self {
            case .link: return "["
            case .bold: return "**"
            case .italic: return "*"
            case .strike: return "~~"
            }
        }

        var closing: String {
            if case .link(let url) = self { return "](\(url))" }
            return opening
        }
    }

    /// Dấu mở/đóng phải nằm sát chữ, nên khoảng trắng ở mép run được dời ra ngoài.
    private func render(_ runs: [Run]) -> String {
        var out = ""
        var open: [Mark] = []
        var space = ""

        for run in runs {
            let core = run.text.trimmingCharacters(in: .whitespaces)
            guard !core.isEmpty else {
                space += run.text
                continue
            }
            let leading = run.text.prefix { $0.isWhitespace }
            let trailing = String(run.text.reversed().prefix { $0.isWhitespace })
            let isBareURL = run.style.link.map { Self.isSameURL(core, $0) } ?? false

            var wanted: [Mark] = []
            if let link = run.style.link, !isBareURL { wanted.append(.link(Self.encode(link))) }
            if run.style.bold { wanted.append(.bold) }
            if run.style.italic { wanted.append(.italic) }
            if run.style.strike { wanted.append(.strike) }
            if !wanted.isEmpty || run.style.code { hasFormatting = true }

            while open.contains(where: { !wanted.contains($0) }) { out += open.removeLast().closing }
            out += space + leading
            for mark in wanted where !open.contains(mark) {
                out += mark.opening
                open.append(mark)
            }
            if run.style.code {
                out += core.contains("`") ? "`` \(core) ``" : "`\(core)`"
            } else {
                out += isBareURL ? core : Self.escape(core)
            }
            space = trailing
        }
        while let mark = open.popLast() { out += mark.closing }
        return out
    }

    private static func escape(_ text: String) -> String {
        let chars = Array(text)
        var out = ""
        for (i, char) in chars.enumerated() {
            switch char {
            case "\\", "*", "`", "~", "[":
                out.append("\\")
            case "_":
                let insideWord = i > 0 && i + 1 < chars.count && chars[i - 1].isLetterOrDigit && chars[i + 1].isLetterOrDigit
                if !insideWord { out.append("\\") }
            case "<":
                if i + 1 < chars.count, chars[i + 1].isLetter || chars[i + 1] == "/" { out.append("\\") }
            default:
                break
            }
            out.append(char)
        }
        return out
    }

    private static func encode(_ url: String) -> String {
        url.replacingOccurrences(of: " ", with: "%20")
            .replacingOccurrences(of: "(", with: "%28")
            .replacingOccurrences(of: ")", with: "%29")
    }

    private static func isSameURL(_ text: String, _ url: String) -> Bool {
        func normalize(_ s: String) -> String {
            var s = s.lowercased()
            for prefix in ["https://", "http://", "mailto:", "tel:"] where s.hasPrefix(prefix) {
                s.removeFirst(prefix.count)
            }
            return s.hasSuffix("/") ? String(s.dropLast()) : s
        }
        return normalize(text) == normalize(url)
    }

    // MARK: - libxml2

    private static func name(_ node: Node) -> String {
        node.pointee.name.map { String(cString: $0).lowercased() } ?? ""
    }

    private static func content(_ node: Node) -> String {
        node.pointee.content.map { String(cString: $0) } ?? ""
    }

    private static func attribute(_ name: String, _ node: Node) -> String? {
        guard let value = xmlGetProp(node, name) else { return nil }
        defer { free(value) }
        return String(cString: value)
    }

    private static func css(_ node: Node) -> [String: String] {
        guard let style = attribute("style", node) else { return [:] }
        var result: [String: String] = [:]
        for declaration in style.lowercased().split(separator: ";") {
            let parts = declaration.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { continue }
            result[parts[0].trimmingCharacters(in: .whitespaces)] = parts[1]
                .replacingOccurrences(of: "!important", with: "")
                .trimmingCharacters(in: .whitespaces)
        }
        return result
    }

    private static func containsBlock(_ node: Node) -> Bool {
        var child = node.pointee.children
        while let current = child {
            let tag = name(current)
            if blockTags.contains(tag) || ["p", "ul", "ol", "pre", "blockquote", "br"].contains(tag) || containsBlock(current) {
                return true
            }
            child = current.pointee.next
        }
        return false
    }
}

private extension Character {
    var isLetterOrDigit: Bool { isLetter || isNumber }
}
