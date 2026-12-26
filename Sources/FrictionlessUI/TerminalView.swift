import AppKit
import FrictionlessCore

/// Shows a rendered screen, repainting only the rows that changed.
@MainActor
public final class TerminalView: NSView {
    public var onAction: ((Action) -> Void)?
    /// Return true when the key was handled.
    public var onKey: ((NSEvent) -> Bool)?
    public var onResize: (() -> Void)?

    public private(set) var painter: GridPainter
    public var pointSize: CGFloat { didSet { if pointSize != oldValue { rebuildPainter() } } }
    private var content = Frame(width: 1, height: 1)
    private var elements: [CellElement] = []

    public init(pointSize: CGFloat) {
        self.pointSize = pointSize
        painter = GridPainter(pointSize: pointSize, scale: NSScreen.main?.backingScaleFactor ?? 2)
        super.init(frame: .zero)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Frictionless Monitor")
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

    public override var isFlipped: Bool { true }
    public override var isOpaque: Bool { true }
    public override var acceptsFirstResponder: Bool { true }
    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    public override var focusRingType: NSFocusRingType { get { .none } set {} }

    /// Prepares for a display before the window is on it.
    public func match(scale: CGFloat) { if scale != painter.scale { rebuildPainter(scale: scale) } }

    private func rebuildPainter(scale: CGFloat? = nil) {
        painter = GridPainter(pointSize: pointSize, scale: scale ?? window?.backingScaleFactor ?? painter.scale)
        needsDisplay = true
        onResize?()
    }

    public override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        if let scale = window?.backingScaleFactor, scale != painter.scale { rebuildPainter() }
    }

    public override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize != frame.size
        super.setFrameSize(newSize)
        if changed { needsDisplay = true; onResize?() }
    }

    /// Cells that fit the current size.
    public var capacity: (columns: Int, rows: Int) {
        (max(Int((bounds.width + 0.01) / painter.cell.width), 1), max(Int((bounds.height + 0.01) / painter.cell.height), 1))
    }

    private var origin: CGPoint {
        let size = painter.size(columns: content.grid.width, rows: content.grid.height)
        func snap(_ v: CGFloat) -> CGFloat { (max(v, 0) * painter.scale).rounded(.down) / painter.scale }
        return CGPoint(x: snap((bounds.width - size.width) / 2), y: snap((bounds.height - size.height) / 2))
    }

    public func show(_ new: Frame) {
        let old = content
        guard new != old else { return }
        content = new
        if old.grid.width != new.grid.width || old.grid.height != new.grid.height {
            needsDisplay = true
        } else {
            for y in 0..<new.grid.height where old.grid.row(y) != new.grid.row(y) {
                setNeedsDisplay(painter.rect(Rect(0, y, new.grid.width, 1)).offsetBy(dx: origin.x, dy: origin.y))
            }
        }
        if old.regions != new.regions { window?.invalidateCursorRects(for: self) }
        refreshAccessibility()
    }

    public override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.setFillColor(.black)
        context.fill(dirtyRect)
        let o = origin
        context.saveGState()
        context.translateBy(x: o.x, y: o.y)
        // `dirtyRect` spans everything that changed; the list holds just the changed rows.
        var rects: UnsafePointer<NSRect>?, count = 0
        getRectsBeingDrawn(&rects, count: &count)
        for i in 0..<count {
            guard let r = rects?[i] else { continue }
            let first = Int(((r.minY - o.y) / painter.cell.height).rounded(.down))
            let last = Int(((r.maxY - o.y) / painter.cell.height).rounded(.up))
            painter.draw(content.grid, rows: max(first, 0)..<max(last, first, 0), in: context)
        }
        context.restoreGState()
    }

    // MARK: Input

    private func cell(at point: NSPoint) -> (x: Int, y: Int) {
        let p = convert(point, from: nil)
        return (Int(((p.x - origin.x) / painter.cell.width).rounded(.down)), Int(((p.y - origin.y) / painter.cell.height).rounded(.down)))
    }

    public override func mouseDown(with event: NSEvent) {
        let at = cell(at: event.locationInWindow)
        if let action = content.action(x: at.x, y: at.y) { onAction?(action) } else { window?.performDrag(with: event) }
    }

    public override func keyDown(with event: NSEvent) {
        if onKey?(event) != true { super.keyDown(with: event) }
    }

    public override func resetCursorRects() {
        for region in content.regions {
            addCursorRect(painter.rect(region.rect).offsetBy(dx: origin.x, dy: origin.y), cursor: .pointingHand)
        }
    }

    // MARK: Accessibility. VoiceOver sees buttons, tabs, checkboxes and spoken readings, not a picture of text.

    public override func isAccessibilityElement() -> Bool { true }
    public override func accessibilityChildren() -> [Any]? { elements }

    private func refreshAccessibility() {
        let total = content.regions.count + content.readouts.count
        let structureChanged = elements.count != total
        while elements.count < total { elements.append(CellElement(parent: self)) }
        if elements.count > total { elements.removeLast(elements.count - total) }
        for (i, region) in content.regions.enumerated() { elements[i].describe(region) }
        for (i, readout) in content.readouts.enumerated() { elements[content.regions.count + i].describe(readout) }
        if structureChanged { NSAccessibility.post(element: self, notification: .layoutChanged) }
    }

    fileprivate func screenRect(_ r: Rect) -> NSRect {
        let local = painter.rect(r).offsetBy(dx: origin.x, dy: origin.y)
        return window?.convertToScreen(convert(local, to: nil)) ?? .zero
    }
}

private final class CellElement: NSAccessibilityElement {
    private weak var owner: TerminalView?
    private var cells = Rect(0, 0, 0, 0)
    private var action: Action?

    @MainActor init(parent: TerminalView) {
        owner = parent
        super.init()
        setAccessibilityParent(parent)
        // Off by default, which makes VoiceOver announce every control as dimmed.
        setAccessibilityEnabled(true)
    }

    @MainActor func describe(_ region: Region) {
        cells = region.rect; action = region.action
        setAccessibilityLabel(region.label)
        switch region.role {
        case .button: setAccessibilityRole(.button); setAccessibilityValue(nil)
        case .tab(let selected): setAccessibilityRole(.radioButton); setAccessibilityValue(selected ? 1 : 0)
        case .checkbox(let on): setAccessibilityRole(.checkBox); setAccessibilityValue(on ? 1 : 0)
        case .value(let text): setAccessibilityRole(.popUpButton); setAccessibilityValue(text)
        }
    }

    @MainActor func describe(_ readout: Readout) {
        cells = readout.rect; action = nil
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(nil)
        setAccessibilityValue(readout.text)
    }

    override func accessibilityFrame() -> NSRect {
        // AppKit only calls accessibility methods on the main thread; the compiler can't know that.
        nonisolated(unsafe) let me = self
        return MainActor.assumeIsolated { me.owner?.screenRect(me.cells) ?? .zero }
    }

    override func accessibilityPerformPress() -> Bool {
        nonisolated(unsafe) let me = self
        return MainActor.assumeIsolated {
            guard let action = me.action, let owner = me.owner else { return false }
            owner.onAction?(action)
            return true
        }
    }
}
