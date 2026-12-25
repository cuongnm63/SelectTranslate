import AppKit

/// Bọc nội dung và phủ `PanelDragOverlay` lên trên để di chuyển và đổi kích thước panel không viền.
final class DraggableContainer: NSView {
    init(content: NSView, minSize: NSSize) {
        super.init(frame: content.frame)
        for view in [content, PanelDragOverlay(minSize: minSize)] {
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            addSubview(view)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) không hỗ trợ") }
}

/// Chỉ bắt chuột ở mép, góc (đổi kích thước) và thanh tiêu đề (di chuyển); còn lại lọt xuống nội dung.
final class PanelDragOverlay: NSView {
    private struct Edges: OptionSet {
        let rawValue: Int
        static let left = Edges(rawValue: 1)
        static let right = Edges(rawValue: 2)
        static let top = Edges(rawValue: 4)
        static let bottom = Edges(rawValue: 8)
        static let move = Edges(rawValue: 16)
    }

    private static let edgeWidth: CGFloat = 6
    private static let cornerSize: CGFloat = 14
    private static let gripSize: CGFloat = 20
    /// Khớp với header của `ResultView`; chừa nút ✕ bên phải.
    private static let headerHeight: CGFloat = 38
    private static let closeButtonWidth: CGFloat = 42

    /// Toạ độ màn hình, không dùng `locationInWindow` vì window đang chạy theo chuột sẽ gây giật.
    var mouseLocation: () -> NSPoint = { NSEvent.mouseLocation }

    private let minSize: NSSize
    private var drag: (edges: Edges, mouse: NSPoint, frame: NSRect)?

    init(minSize: NSSize) {
        self.minSize = minSize
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) không hỗ trợ") }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        edges(at: convert(point, from: superview)).isEmpty ? nil : self
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        let edges = edges(at: convert(event.locationInWindow, from: nil))
        drag = (edges, mouseLocation(), window.frame)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window, let drag else { return }
        let mouse = mouseLocation()
        let dx = mouse.x - drag.mouse.x
        let dy = mouse.y - drag.mouse.y
        var frame = drag.frame

        if drag.edges.contains(.move) {
            window.setFrameOrigin(NSPoint(x: frame.minX + dx, y: frame.minY + dy))
            return
        }
        if drag.edges.contains(.right) { frame.size.width = max(minSize.width, frame.width + dx) }
        if drag.edges.contains(.left) {
            frame.size.width = max(minSize.width, frame.width - dx)
            frame.origin.x = drag.frame.maxX - frame.width
        }
        if drag.edges.contains(.top) { frame.size.height = max(minSize.height, frame.height + dy) }
        if drag.edges.contains(.bottom) {
            frame.size.height = max(minSize.height, frame.height - dy)
            frame.origin.y = drag.frame.maxY - frame.height
        }
        window.setFrame(frame, display: true)
    }

    override func mouseUp(with event: NSEvent) { drag = nil }

    override func resetCursorRects() {
        let edge = Self.edgeWidth
        addCursorRect(headerRect, cursor: .openHand)
        addCursorRect(NSRect(x: 0, y: 0, width: edge, height: bounds.height), cursor: .resizeLeftRight)
        addCursorRect(NSRect(x: bounds.maxX - edge, y: 0, width: edge, height: bounds.height), cursor: .resizeLeftRight)
        addCursorRect(NSRect(x: 0, y: 0, width: bounds.width, height: edge), cursor: .resizeUpDown)
        addCursorRect(NSRect(x: 0, y: bounds.maxY - edge, width: bounds.width, height: edge), cursor: .resizeUpDown)
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath()
        path.lineWidth = 1.5
        path.lineCapStyle = .round
        for length in [CGFloat(5), 10] {
            path.move(to: NSPoint(x: bounds.maxX - 5 - length, y: 5))
            path.line(to: NSPoint(x: bounds.maxX - 5, y: 5 + length))
        }
        NSColor.secondaryLabelColor.setStroke()
        path.stroke()

        NSColor.tertiaryLabelColor.setFill()
        let handle = NSRect(x: bounds.midX - 18, y: bounds.maxY - 10, width: 36, height: 4)
        NSBezierPath(roundedRect: handle, xRadius: 2, yRadius: 2).fill()
    }

    private var headerRect: NSRect {
        NSRect(
            x: Self.edgeWidth, y: bounds.maxY - Self.headerHeight,
            width: bounds.width - Self.edgeWidth - Self.closeButtonWidth, height: Self.headerHeight - Self.edgeWidth
        )
    }

    private func edges(at point: NSPoint) -> Edges {
        guard bounds.contains(point) else { return [] }
        if point.x > bounds.maxX - Self.gripSize, point.y < Self.gripSize { return [.right, .bottom] }

        let edge = Self.edgeWidth
        let onVertical = point.x < edge || point.x > bounds.maxX - edge
        let onHorizontal = point.y < edge || point.y > bounds.maxY - edge
        guard onVertical || onHorizontal else { return headerRect.contains(point) ? .move : [] }
        // Sát mép thì nới vùng góc ra để dễ kéo chéo.
        let xReach = onHorizontal ? Self.cornerSize : edge
        let yReach = onVertical ? Self.cornerSize : edge
        var result: Edges = []
        if point.x < xReach { result.insert(.left) }
        if point.x > bounds.maxX - xReach { result.insert(.right) }
        if point.y < yReach { result.insert(.bottom) }
        if point.y > bounds.maxY - yReach { result.insert(.top) }
        return result
    }
}
