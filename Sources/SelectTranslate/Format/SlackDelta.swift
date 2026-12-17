import AppKit

/// Ô soạn tin của Slack không copy ra HTML, chỉ có Quill Delta (`slack/texty`) nằm trong
/// clipboard riêng của Chromium. Đổi Delta sang HTML để dùng chung `HTMLToMarkdown`.
enum SlackDelta {
    private static let chromiumType = NSPasteboard.PasteboardType("org.chromium.web-custom-data")

    static func html(from pasteboard: NSPasteboard) -> String? {
        guard let data = pasteboard.data(forType: chromiumType),
              let json = chromiumEntries(data)["slack/texty"],
              let root = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let ops = root["ops"] as? [[String: Any]]
        else { return nil }
        return html(ops: ops)
    }

    // MARK: - Delta → HTML

    private struct Line {
        var html = ""
        var text = ""
        var attributes: [String: Any] = [:]

        var isCode: Bool { SlackDelta.isOn(attributes["code-block"]) }
        var isQuote: Bool { SlackDelta.isOn(attributes["blockquote"]) }
    }

    private static func html(ops: [[String: Any]]) -> String {
        var lines: [Line] = []
        var current = Line()
        for op in ops {
            let attributes = op["attributes"] as? [String: Any] ?? [:]
            let parts = text(of: op["insert"]).components(separatedBy: "\n")
            for (index, part) in parts.enumerated() {
                if index > 0 {
                    // Trong Delta, kiểu của cả dòng (list, quote...) gắn vào ký tự xuống dòng.
                    current.attributes = attributes
                    lines.append(current)
                    current = Line()
                }
                current.html += inlineHTML(part, attributes)
                current.text += part
            }
        }
        if !current.text.isEmpty { lines.append(current) }

        var html = ""
        var index = 0
        while index < lines.count {
            let line = lines[index]
            let group = lines[index...].prefix { $0.isCode == line.isCode && $0.isQuote == line.isQuote }
            index += group.count
            let body = line.isCode
                ? "<pre>" + Markdown.escape(group.map(\.text).joined(separator: "\n")) + "</pre>"
                : group.map(lineHTML).joined()
            html += line.isQuote ? "<blockquote>\(body)</blockquote>" : body
        }
        return "<div style=\"white-space: pre-wrap\">\(html)</div>"
    }

    private static func lineHTML(_ line: Line) -> String {
        if let list = line.attributes["list"] as? String {
            let tag = list == "ordered" ? "ol" : "ul"
            let indent = line.attributes["indent"] as? Int ?? 0
            return "<\(tag) data-indent=\"\(indent)\"><li>\(line.html)</li></\(tag)>"
        }
        return "<div>\(line.text.isEmpty ? "<br>" : line.html)</div>"
    }

    private static func inlineHTML(_ text: String, _ attributes: [String: Any]) -> String {
        guard !text.isEmpty else { return "" }
        var html = Markdown.escape(text)
        for (attribute, tag) in [("code", "code"), ("strike", "s"), ("italic", "i"), ("bold", "b")]
        where isOn(attributes[attribute]) {
            html = "<\(tag)>\(html)</\(tag)>"
        }
        if let link = attributes["link"] as? String { html = "<a href=\"\(Markdown.escape(link))\">\(html)</a>" }
        return html
    }

    /// Chữ, hoặc phần nhìn thấy của mention / emoji, ví dụ `{"slackemoji": {"text": ":tada:"}}`.
    private static func text(of insert: Any?) -> String {
        if let text = insert as? String { return text }
        guard let embed = (insert as? [String: Any])?.values.first as? [String: Any] else { return "" }
        return ["label", "text", "name"].lazy.compactMap { embed[$0] as? String }.first ?? ""
    }

    private static func isOn(_ value: Any?) -> Bool {
        guard let value else { return false }
        return (value as? Bool) ?? !(value is NSNull)
    }

    // MARK: - Chromium Pickle

    /// [cỡ payload][số mục] rồi các cặp (kiểu, dữ liệu); mỗi chuỗi là [độ dài][UTF-16, đệm tới 4 byte].
    private static func chromiumEntries(_ data: Data) -> [String: String] {
        let bytes = [UInt8](data)
        var offset = 4

        func readInt() -> Int? {
            guard offset + 4 <= bytes.count else { return nil }
            defer { offset += 4 }
            return (0..<4).reduce(0) { $0 | Int(bytes[offset + $1]) << (8 * $1) }
        }
        func readString() -> String? {
            guard let length = readInt(), offset + length * 2 <= bytes.count else { return nil }
            defer { offset += (length * 2 + 3) / 4 * 4 }
            return String(bytes: bytes[offset..<(offset + length * 2)], encoding: .utf16LittleEndian)
        }

        var entries: [String: String] = [:]
        guard let count = readInt() else { return entries }
        for _ in 0..<min(count, 100) {
            guard let type = readString(), let value = readString() else { break }
            entries[type] = value
        }
        return entries
    }
}
