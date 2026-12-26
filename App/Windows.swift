import AppKit
import FrictionlessCore

/// The panel that drops from the menu bar: borderless, square and black, like a terminal.
@MainActor
final class DropPanel: NSPanel, NSWindowDelegate {
    private let controller: ScreenController
    private var clickMonitor: Any?
    private weak var anchor: NSStatusBarButton?
    private var anchorID: NSUserInterfaceItemIdentifier?
    private var closedAt = -Double.infinity
    var onDismiss: () -> Void = {}

    init(controller: ScreenController) {
        self.controller = controller
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        title = "Frictionless Monitor"
        isReleasedWhenClosed = false
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        appearance = NSAppearance(named: .darkAqua)
        backgroundColor = .black
        hasShadow = true
        animationBehavior = .none
        delegate = self
        contentView = controller.view
        controller.isVisible = { [weak self] in self?.isVisible ?? false }
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { dismiss() }

    /// A second click on the same menu bar item closes the panel.
    func toggle(at button: NSStatusBarButton?, page: Page) {
        let sameButton = anchor === button
        if isVisible, sameButton { dismiss(); return }
        // The click that dismissed the panel may arrive here a moment later; don't reopen it.
        if sameButton, ProcessInfo.processInfo.systemUptime - closedAt < 0.25 { return }
        show(at: button, page: page)
    }

    func show(at button: NSStatusBarButton?, page: Page) {
        anchor = button
        anchorID = button?.identifier
        fit()
        controller.go(page)
        makeKeyAndOrderFront(nil)
        makeFirstResponder(controller.view)
        controller.render(force: true)
        if clickMonitor == nil {
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.dismiss() }
        }
    }

    func dismiss() {
        guard isVisible else { return }
        closedAt = ProcessInfo.processInfo.systemUptime
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        orderOut(nil)
        onDismiss()
    }

    func windowDidResignKey(_ notification: Notification) { dismiss() }

    /// Changing the layout replaces the menu bar items. Follow the same gauge's new one, so a click on it still closes the panel.
    func reanchor(to buttons: [NSStatusBarButton]) {
        guard !buttons.contains(where: { $0 === anchor }) else { return }
        anchor = buttons.first { $0.identifier == anchorID } ?? buttons.first
    }

    /// Sizes to a whole number of cells and stays inside the screen the menu bar item is on.
    func fit() {
        let screen = anchor?.window?.screen ?? NSScreen.main
        guard let screen, case let area = screen.visibleFrame else { return }
        // Cells differ in size between display densities, so measure for the display it is about to open on.
        controller.view.match(scale: screen.backingScaleFactor)
        let cell = controller.view.painter.cell
        let margin: CGFloat = 6
        let columns = min(Screen.minimumWidth, Int((area.width - margin * 2) / cell.width))
        let rows = min(Screen.minimumHeight, Int((area.height - margin * 2) / cell.height))
        let size = NSSize(width: cell.width * CGFloat(columns) + 8, height: cell.height * CGFloat(rows) + 8)
        var origin = NSPoint(x: area.maxX - size.width - margin, y: area.maxY - size.height - 2)
        if let button = anchor, let host = button.window {
            let frame = host.convertToScreen(button.convert(button.bounds, to: nil))
            origin.x = min(max(frame.midX - size.width / 2, area.minX + margin), area.maxX - size.width - margin)
        }
        setFrame(NSRect(origin: origin, size: size), display: true)
    }
}

/// The free-standing window. Resizes by whole cells and drags by any empty spot.
@MainActor
final class MonitorWindow: NSWindow {
    private let controller: ScreenController

    init(controller: ScreenController) {
        self.controller = controller
        let cell = controller.view.painter.cell
        super.init(contentRect: NSRect(x: 0, y: 0, width: cell.width * 112 + 8, height: cell.height * 36 + 8),
                   styleMask: [.borderless, .resizable, .miniaturizable, .closable], backing: .buffered, defer: true)
        title = "Frictionless Monitor"
        isReleasedWhenClosed = false
        appearance = NSAppearance(named: .darkAqua)
        backgroundColor = .black
        hasShadow = true
        contentView = controller.view
        controller.isVisible = { [weak self] in self?.isVisible ?? false }
        applyLimits()
        center()
        setFrameAutosaveName("MonitorWindow")
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    // Borderless windows ignore these commands unless told otherwise.
    override func performClose(_ sender: Any?) { close() }
    override func performMiniaturize(_ sender: Any?) { miniaturize(sender) }
    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        item.action == #selector(performClose(_:)) || item.action == #selector(performMiniaturize(_:)) || super.validateUserInterfaceItem(item)
    }

    func applyLimits() {
        let cell = controller.view.painter.cell
        contentMinSize = NSSize(width: cell.width * CGFloat(Screen.minimumWidth) + 8, height: cell.height * CGFloat(Screen.minimumHeight) + 8)
        contentResizeIncrements = NSSize(width: 1, height: 1)
        var frame = self.frame
        if frame.width < contentMinSize.width || frame.height < contentMinSize.height {
            let top = frame.maxY
            frame.size = NSSize(width: max(frame.width, contentMinSize.width), height: max(frame.height, contentMinSize.height))
            frame.origin.y = top - frame.height
            setFrame(frame, display: true)
        }
    }

    func show(page: Page?) {
        if let page { controller.go(page) }
        if screen == nil { center() } // The display it was last on may be gone.
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
        makeFirstResponder(controller.view)
        controller.render(force: true)
    }
}
