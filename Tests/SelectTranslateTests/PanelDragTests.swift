import AppKit
import SwiftUI
import Testing
@testable import SelectTranslate

@MainActor
@Suite struct PanelDragTests {
    private let minSize = NSSize(width: 320, height: 220)

    /// Giả lập kéo chuột trên panel, toạ độ màn hình.
    private func drag(from start: NSPoint, by delta: NSSize) throws -> NSRect {
        _ = NSApplication.shared
        let panel = FloatingPanel(size: NSSize(width: 440, height: 420), resizable: true)
        let host = FirstMouseHostingView(rootView: Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity))
        panel.contentView = DraggableContainer(content: host, minSize: minSize)
        panel.setFrame(NSRect(x: 300, y: 300, width: 440, height: 420), display: false)

        var mouse = start
        func event(_ type: NSEvent.EventType, _ progress: CGFloat) throws -> NSEvent {
            mouse = NSPoint(x: start.x + delta.width * progress, y: start.y + delta.height * progress)
            return try #require(NSEvent.mouseEvent(
                with: type, location: panel.convertPoint(fromScreen: mouse), modifierFlags: [], timestamp: 0,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            ))
        }
        let overlay = try #require(
            panel.contentView?.hitTest(panel.convertPoint(fromScreen: start)) as? PanelDragOverlay
        )
        overlay.mouseLocation = { mouse }
        overlay.mouseDown(with: try event(.leftMouseDown, 0))
        overlay.mouseDragged(with: try event(.leftMouseDragged, 0.5))
        overlay.mouseDragged(with: try event(.leftMouseDragged, 1))
        overlay.mouseUp(with: try event(.leftMouseUp, 1))
        #expect(host.frame.size == panel.frame.size)
        return panel.frame
    }

    @Test func gripGrowsDownRight() throws {
        let frame = try drag(from: NSPoint(x: 730, y: 310), by: NSSize(width: 100, height: -80))
        #expect(frame == NSRect(x: 300, y: 220, width: 540, height: 500))
    }

    @Test func leftEdgeKeepsRightSideAndMinimum() throws {
        let frame = try drag(from: NSPoint(x: 302, y: 500), by: NSSize(width: 300, height: 0))
        #expect(frame == NSRect(x: 420, y: 300, width: 320, height: 420))
    }

    @Test func headerMovesWithoutResizing() throws {
        let frame = try drag(from: NSPoint(x: 400, y: 700), by: NSSize(width: -150, height: 60))
        #expect(frame == NSRect(x: 150, y: 360, width: 440, height: 420))
    }

    @Test func middleAndCloseButtonPassThrough() {
        let container = DraggableContainer(content: NSView(frame: NSRect(x: 0, y: 0, width: 440, height: 420)), minSize: minSize)
        #expect(!(container.hitTest(NSPoint(x: 220, y: 210)) is PanelDragOverlay))
        #expect(!(container.hitTest(NSPoint(x: 418, y: 398)) is PanelDragOverlay))
    }
}
