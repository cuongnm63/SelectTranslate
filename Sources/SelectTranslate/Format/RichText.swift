import AppKit

/// Text kèm thông tin có phải Markdown không. Text thuần giữ nguyên văn, để `__init__` hay
/// `2 * 3 * 4` không bị hiểu nhầm là định dạng.
struct RichText: Equatable {
    var text: String
    var isMarkdown = false

    var plain: String { isMarkdown ? Markdown.plain(text) : text }

    /// Đọc nội dung vừa copy: ưu tiên HTML (hoặc Delta của Slack) nếu có định dạng, không thì text thuần.
    init?(pasteboard: NSPasteboard) {
        if let html = pasteboard.string(forType: .html) ?? SlackDelta.html(from: pasteboard),
           let markdown = HTMLToMarkdown.convert(html) {
            self.init(text: markdown, isMarkdown: true)
            return
        }
        guard let text = pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty
        else { return nil }
        self.init(text: text)
    }

    init(text: String, isMarkdown: Bool = false) {
        self.text = text
        self.isMarkdown = isMarkdown
    }

    func write(to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        if isMarkdown {
            item.setString("<meta charset=\"utf-8\">" + Markdown.html(text), forType: .html)
        }
        item.setString(plain, forType: .string)
        pasteboard.writeObjects([item])
    }
}
