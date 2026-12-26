import AppKit
import FrictionlessCore
import FrictionlessUI

/// Menu bar items. Drawn as template content, so macOS keeps them legible on any wallpaper.
@MainActor
final class StatusBar: NSObject {
    private let monitor: Monitor
    private var items: [(item: NSStatusItem, gauges: [Gauge])] = []
    private var layout: Layout?
    private var drawn: [ObjectIdentifier: String] = [:]
    private var turn = 0
    private var rotation: Timer?
    var onClick: (NSStatusBarButton, Page) -> Void = { _, _ in }
    var makeMenu: () -> NSMenu = { NSMenu() }

    /// Whatever forces the items to be rebuilt when it changes.
    private struct Layout: Equatable { var mode: Prefs.Layout, gauges: [Gauge], seconds: Int }

    init(monitor: Monitor) {
        self.monitor = monitor
        super.init()
        monitor.observe { [weak self] in self?.refresh() }
        refresh()
    }

    /// In the order the gauges are listed, left to right.
    var buttons: [NSStatusBarButton] { items.reversed().compactMap(\.item.button) }
    var firstButton: NSStatusBarButton? { items.first?.item.button }

    func refresh() {
        let prefs = monitor.prefs
        let wanted = Layout(mode: prefs.layout, gauges: prefs.visible, seconds: prefs.rotationSeconds)
        if wanted != layout { rebuild(wanted) }
        for (item, gauges) in items { update(item, gauges) }
    }

    private func rebuild(_ new: Layout) {
        layout = new
        rotation?.invalidate(); rotation = nil
        drawn.removeAll()
        // macOS adds new items on the left, so the last gauge goes in first.
        let groups: [[Gauge]] = new.mode == .split && !new.gauges.isEmpty ? new.gauges.reversed().map { [$0] } : [new.gauges]
        let names = groups.map { new.mode == .split ? "gauge-\($0.first?.rawValue ?? "none")" : "main" }
        if names == items.map({ $0.item.autosaveName ?? "" }) {
            // Removing an item makes macOS forget where the user dragged it, so keep the ones that still fit.
            items = zip(items, groups).map { ($0.item, $1) }
        } else {
            items.forEach { NSStatusBar.system.removeStatusItem($0.item) }
            items = zip(names, groups).map { (makeItem($0), $1) }
        }
        if new.mode == .rotate, new.gauges.count > 1 {
            let timer = Timer(timeInterval: Double(new.seconds), repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.turn += 1; self?.refresh() }
            }
            timer.tolerance = 0.2
            RunLoop.main.add(timer, forMode: .common)
            rotation = timer
        }
    }

    private func makeItem(_ name: String) -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = name
        item.button?.identifier = NSUserInterfaceItemIdentifier(name)
        item.button?.target = self
        item.button?.action = #selector(clicked(_:))
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        return item
    }

    private func update(_ item: NSStatusItem, _ gauges: [Gauge]) {
        guard let button = item.button else { return }
        let rotating = monitor.prefs.layout == .rotate
        let current = gauges.isEmpty ? [] : rotating ? [gauges[turn % gauges.count]] : gauges
        // While rotating, hold the width of the widest gauge so neighbouring items never shuffle.
        let strip = GaugeStrip(current, reserving: rotating ? gauges : [], snapshot: monitor.latest, history: monitor.history, prefs: monitor.prefs)
        // Redraw only when something visible changed; most seconds, most gauges have not.
        guard drawn[ObjectIdentifier(item)] != strip.key else { return }
        drawn[ObjectIdentifier(item)] = strip.key
        button.image = strip.isEmpty ? Self.placeholder : strip.image
        button.imagePosition = .imageOnly
        button.setAccessibilityLabel(strip.isEmpty ? "Frictionless Monitor" : "Frictionless Monitor, \(strip.spoken)")
    }

    /// Shown when every gauge is switched off, so there is still something to click.
    private static let placeholder: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 16), flipped: false) { _ in
            NSColor.black.setFill()
            for (i, h) in [3, 6, 11, 5, 8].enumerated() { NSRect(x: 1 + i * 3, y: 3, width: 2, height: h).fill() }
            return true
        }
        image.isTemplate = true
        return image
    }()

    @objc private func clicked(_ sender: NSStatusBarButton) {
        guard let entry = items.first(where: { $0.item.button === sender }) else { return }
        let event = NSApp.currentEvent
        if event?.type == .rightMouseDown || event?.modifierFlags.contains(.control) == true {
            entry.item.menu = makeMenu()
            sender.performClick(nil)
            entry.item.menu = nil
            return
        }
        onClick(sender, monitor.prefs.layout == .split ? entry.gauges.first?.page ?? .overview : .overview)
    }
}
