import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Quản lý 2 panel: nút trigger nhỏ cạnh con trỏ và popup kết quả.
final class PopupController {
    static let resultSize = NSSize(width: 440, height: 420)
    static let resultMinSize = NSSize(width: 320, height: 220)
    static func triggerSize(showRewrite: Bool) -> NSSize {
        NSSize(width: showRewrite ? 68 : 36, height: 36)
    }

    let session = TranslationSession()

    private let triggerPanel = FloatingPanel(size: PopupController.triggerSize(showRewrite: false))
    private let resultPanel = FloatingPanel(size: PopupController.resultSize, resizable: true)
    private var triggerHost: FirstMouseHostingView<TriggerButton>!
    private var pendingSelection: SelectionReader.Selection?
    private var pendingPoint = NSPoint.zero
    /// Tách khỏi `sourceApp` vì popup kết quả cũ có thể vẫn đang mở khi nút trigger hiện.
    private var pendingApp: NSRunningApplication?
    /// App chứa vùng chọn — kích hoạt lại trước khi dán bản viết lại.
    private var sourceApp: NSRunningApplication?
    private var autoHide: DispatchWorkItem?
    /// Tăng mỗi lần mở/đóng để bỏ kết quả ⌘C về trễ.
    private var openGeneration = 0

    init() {
        triggerHost = FirstMouseHostingView(rootView: makeTrigger(showRewrite: false))
        triggerPanel.contentView = triggerHost
        let resultHost = FirstMouseHostingView(
            rootView: ResultView(
                session: session,
                onClose: { [weak self] in self?.hideAll() },
                onReplace: { [weak self] content in self?.replaceSelection(with: content) }
            )
        )
        resultPanel.contentView = DraggableContainer(content: resultHost, minSize: Self.resultMinSize)
        resultPanel.contentMinSize = Self.resultMinSize
        resultPanel.setContentSize(Self.resultSize)
        // Nhớ kích thước người dùng đã kéo; vị trí luôn được `place` đặt lại.
        resultPanel.setFrameAutosaveName("ResultPanel")
    }

    var isVisible: Bool { triggerPanel.isVisible || resultPanel.isVisible }

    // MARK: - Public

    func showTrigger(selection: SelectionReader.Selection, at point: NSPoint) {
        openGeneration += 1
        pendingSelection = selection
        pendingPoint = point
        pendingApp = NSWorkspace.shared.frontmostApplication
        triggerHost.rootView = makeTrigger(showRewrite: selection.editable)
        triggerPanel.setContentSize(Self.triggerSize(showRewrite: selection.editable))
        place(triggerPanel, near: point, above: true)
        triggerPanel.orderFrontRegardless()
        scheduleAutoHide()
    }

    func showResult(content: RichText, mode: TranslationSession.Mode, at point: NSPoint) {
        cancelAutoHide()
        triggerPanel.orderOut(nil)
        session.start(content: content, mode: mode)
        place(resultPanel, near: point, above: false)
        resultPanel.orderFrontRegardless()
    }

    /// Dùng cho phím tắt ⌥D (dịch) / ⌥R (viết lại). Người dùng chủ động bấm nên luôn cho viết lại,
    /// kể cả khi đọc bằng ⌘C (app không hỗ trợ AX) — "Thay thế" dán bằng ⌘V nên vẫn chạy được.
    func openCurrentSelection(mode: TranslationSession.Mode) {
        openGeneration += 1
        let generation = openGeneration
        SelectionReader.readFormatted { [weak self] selection in
            guard let self, generation == self.openGeneration else { return }
            guard let selection else {
                NSSound.beep()
                return
            }
            self.sourceApp = NSWorkspace.shared.frontmostApplication
            self.showResult(content: selection.content, mode: mode, at: NSEvent.mouseLocation)
        }
    }

    /// Click ra ngoài chỉ ẩn nút trigger; popup kết quả ở lại tới khi bấm ✕ hoặc Esc.
    func hideTrigger() {
        openGeneration += 1
        cancelAutoHide()
        triggerPanel.orderOut(nil)
    }

    func hideAll() {
        hideTrigger()
        if resultPanel.isVisible {
            resultPanel.orderOut(nil)
            session.cancel()
        }
    }

    /// Dán đè bản viết lại vào vùng đang chọn: ⌘V rồi khôi phục clipboard cũ. Dùng ⌘V thay vì
    /// ghi kAXSelectedText vì Chrome/Electron hay báo thành công mà không đổi gì.
    func replaceSelection(with content: RichText) {
        let app = sourceApp
        hideAll()
        // Popup có thể đã thành key window (khi click vào text) → trả focus về app nguồn.
        if #available(macOS 14, *) {
            app?.activate()
        } else {
            app?.activate(options: [])
        }
        waitUntilFrontmost(app) { isFrontmost in
            guard isFrontmost else {
                // Không chuyển được về app nguồn: để sẵn trong clipboard thay vì dán nhầm app.
                content.write(to: .general)
                NSSound.beep()
                return
            }
            let pasteboard = NSPasteboard.general
            let snapshot = PasteboardSnapshot(pasteboard)
            content.write(to: pasteboard)
            KeyPoster.press(key: CGKeyCode(kVK_ANSI_V), flags: .maskCommand)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                snapshot.restore(to: pasteboard)
            }
        }
    }

    // MARK: - Private

    private func waitUntilFrontmost(
        _ app: NSRunningApplication?, attempts: Int = 10, completion: @escaping (Bool) -> Void
    ) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            if let app, NSWorkspace.shared.frontmostApplication == app {
                completion(true)
            } else if let self, app != nil, attempts > 1 {
                self.waitUntilFrontmost(app, attempts: attempts - 1, completion: completion)
            } else {
                completion(false)
            }
        }
    }

    private func makeTrigger(showRewrite: Bool) -> TriggerButton {
        TriggerButton(
            showRewrite: showRewrite,
            onTranslate: { [weak self] in self?.openFromTrigger(mode: .translate) },
            onRewrite: { [weak self] in self?.openFromTrigger(mode: .rewrite) }
        )
    }

    private func openFromTrigger(mode: TranslationSession.Mode) {
        cancelAutoHide()
        // Ẩn trước để ⌘C tới app nguồn chứ không phải panel này.
        triggerPanel.orderOut(nil)
        openGeneration += 1
        let generation = openGeneration
        SelectionReader.readFormatted(known: pendingSelection) { [weak self] selection in
            guard let self, generation == self.openGeneration, let selection else { return }
            self.sourceApp = self.pendingApp
            self.showResult(content: selection.content, mode: mode, at: self.pendingPoint)
        }
    }

    private func scheduleAutoHide() {
        cancelAutoHide()
        let item = DispatchWorkItem { [weak self] in self?.triggerPanel.orderOut(nil) }
        autoHide = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: item)
    }

    private func cancelAutoHide() {
        autoHide?.cancel()
        autoHide = nil
    }

    /// Đặt panel cạnh con trỏ, luôn nằm gọn trong màn hình chứa con trỏ.
    private func place(_ panel: NSPanel, near point: NSPoint, above: Bool) {
        let size = panel.frame.size
        let gap: CGFloat = 10
        var origin = above
            ? NSPoint(x: point.x + 4, y: point.y + gap)
            : NSPoint(x: point.x - 24, y: point.y - size.height - gap)

        let screen = NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main
        if let frame = screen?.visibleFrame {
            if above, origin.y + size.height > frame.maxY { origin.y = point.y - size.height - gap }
            if !above, origin.y < frame.minY { origin.y = point.y + gap }
            origin.x = min(max(origin.x, frame.minX + 8), frame.maxX - size.width - 8)
            origin.y = min(max(origin.y, frame.minY + 8), frame.maxY - size.height - 8)
        }
        panel.setFrameOrigin(origin)
    }
}
