import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Đọc text đang được bôi đen ở app đang active.
/// 1) Accessibility API (kAXSelectedTextAttribute) — không đụng clipboard.
/// 2) Fallback: giả lập ⌘C, đọc clipboard rồi khôi phục clipboard cũ.
enum SelectionReader {
    enum FallbackPolicy {
        case never
        /// Chỉ dùng ⌘C khi app không hỗ trợ AX (Electron, một số app Java...).
        case whenUnsupported
    }

    struct Selection {
        let content: RichText
        /// Vùng chọn nằm trong ô sửa được (text field...) → có thể "Viết lại" và dán đè.
        /// Đọc bằng ⌘C thì không biết được nên luôn là false.
        let editable: Bool
        /// Đọc bằng ⌘C nên `content` đã có định dạng (AX chỉ trả về text thuần).
        var viaCopy = false
    }

    private enum AXResult {
        case text(String, editable: Bool)
        case empty
        case unsupported
    }

    private static let editableRoles: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox"]

    static func read(fallback: FallbackPolicy, completion: @escaping (Selection?) -> Void) {
        let result = readViaAccessibility()
        switch (result, fallback) {
        case (.text(let text, let editable), _):
            completion(Selection(content: RichText(text: text), editable: editable))
        case (.unsupported, .whenUnsupported):
            readViaCopy(completion: completion)
        default:
            completion(nil)
        }
    }

    /// Đọc kèm định dạng bằng ⌘C, chỉ gọi khi người dùng chủ động bấm nút / phím tắt.
    /// `known` là kết quả đã đọc trước đó, dùng khi app không copy được.
    static func readFormatted(known: Selection? = nil, completion: @escaping (Selection?) -> Void) {
        if let known, known.viaCopy {
            completion(known)
            return
        }
        var fallback = known
        if fallback == nil, case .text(let text, let editable) = readViaAccessibility() {
            fallback = Selection(content: RichText(text: text), editable: editable)
        }
        readViaCopy { completion($0 ?? fallback) }
    }

    private static func readViaAccessibility() -> AXResult {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.3)

        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
              let focusedRef,
              CFGetTypeID(focusedRef) == AXUIElementGetTypeID()
        else { return .unsupported }

        let focused = focusedRef as! AXUIElement
        var valueRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(focused, kAXSelectedTextAttribute as CFString, &valueRef) == .success,
              let text = valueRef as? String
        else { return .unsupported }

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? .empty : .text(trimmed, editable: isEditable(focused))
    }

    private static func isEditable(_ element: AXUIElement) -> Bool {
        var settable: DarwinBoolean = false
        if AXUIElementIsAttributeSettable(element, kAXSelectedTextAttribute as CFString, &settable) == .success,
           settable.boolValue {
            return true
        }
        var roleRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef) == .success,
              let role = roleRef as? String
        else { return false }
        return editableRoles.contains(role)
    }

    private static func readViaCopy(completion: @escaping (Selection?) -> Void) {
        let pasteboard = NSPasteboard.general
        let snapshot = PasteboardSnapshot(pasteboard)
        let before = pasteboard.changeCount

        KeyPoster.press(key: CGKeyCode(kVK_ANSI_C), flags: .maskCommand)

        waitForCopy(pasteboard, after: before, attemptsLeft: 20) { copied in
            guard copied else {
                completion(nil)
                return
            }
            let content = RichText(pasteboard: pasteboard)
            snapshot.restore(to: pasteboard)
            completion(content.map { Selection(content: $0, editable: false, viaCopy: true) })
        }
    }

    /// Chờ app đích ghi clipboard, tối đa ~0.4s.
    private static func waitForCopy(
        _ pasteboard: NSPasteboard, after changeCount: Int, attemptsLeft: Int, completion: @escaping (Bool) -> Void
    ) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
            if pasteboard.changeCount != changeCount {
                // changeCount tăng ngay khi app xoá clipboard, trước khi ghi xong dữ liệu.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { completion(true) }
            } else if attemptsLeft > 1 {
                waitForCopy(pasteboard, after: changeCount, attemptsLeft: attemptsLeft - 1, completion: completion)
            } else {
                completion(false)
            }
        }
    }
}

enum KeyPoster {
    static func press(key: CGKeyCode, flags: CGEventFlags) {
        let source = CGEventSource(stateID: .combinedSessionState)
        let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
        down?.flags = flags
        up?.flags = flags
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }
}

/// Lưu toàn bộ nội dung clipboard (mọi kiểu dữ liệu) để khôi phục sau khi đọc bằng ⌘C.
struct PasteboardSnapshot {
    private let items: [[NSPasteboard.PasteboardType: Data]]

    init(_ pasteboard: NSPasteboard) {
        items = (pasteboard.pasteboardItems ?? []).map { item in
            var dict: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) { dict[type] = data }
            }
            return dict
        }
    }

    func restore(to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        let restored: [NSPasteboardItem] = items.map { dict in
            let item = NSPasteboardItem()
            for (type, data) in dict { item.setData(data, forType: type) }
            return item
        }
        if !restored.isEmpty { pasteboard.writeObjects(restored) }
    }
}
