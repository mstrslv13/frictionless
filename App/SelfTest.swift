#if DEBUG
import AppKit
import FrictionlessCore

/// Drives the running app from the inside: `FrictionlessMonitor --self-test`. Debug builds only.
/// It covers what unit tests can't reach: menu bar clicks, the panel, the right-click menu, sleep and wake.
@MainActor
struct SelfTest {
    let monitor: Monitor, statusBar: StatusBar, panel: DropPanel, screen: ScreenController

    static var isRequested: Bool { CommandLine.arguments.contains("--self-test") }

    func run() async {
        var failures = 0
        func check(_ name: String, _ passed: Bool) {
            print(passed ? "ok    \(name)" : "FAIL  \(name)")
            if !passed { failures += 1 }
        }
        func settle(_ seconds: Double = 0.35) async { try? await Task.sleep(for: .seconds(seconds)) }
        /// A mouse press delivered to the button's window, the way AppKit delivers a real one.
        func press(_ button: NSStatusBarButton, _ type: NSEvent.EventType) {
            guard let window = button.window else { return }
            let point = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
            for kind in [type, type == .leftMouseDown ? .leftMouseUp : .rightMouseUp] {
                if let event = NSEvent.mouseEvent(with: kind, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                    NSApp.postEvent(event, atStart: false)
                }
            }
        }

        let saved = monitor.prefs
        await settle(1.5)
        for layout in Prefs.Layout.allCases {
            monitor.edit { $0 = Prefs(); $0.shown = Set(Gauge.allCases); $0.layout = layout }
            await settle(0.8)
            let buttons = statusBar.buttons
            check("\(layout): \(buttons.count) menu bar item(s)", buttons.count == (layout == .split ? Gauge.allCases.count : 1))
            check("\(layout): every item has a picture and a spoken label", buttons.allSatisfy { $0.image != nil && $0.accessibilityLabel()?.isEmpty == false })
            for (i, button) in buttons.enumerated() {
                let expected = layout == .split ? monitor.prefs.visible[i].page : .overview
                press(button, .leftMouseDown); await settle()
                check("\(layout): click opens \(expected)", panel.isVisible && screen.page == expected)
                check("\(layout): panel is on screen", NSScreen.screens.contains { $0.visibleFrame.insetBy(dx: -1, dy: -1).contains(panel.frame) })
                press(button, .leftMouseDown); await settle()
                check("\(layout): second click closes it", !panel.isVisible)
            }
        }

        monitor.edit { $0 = Prefs(); $0.shown = Set(Gauge.allCases); $0.layout = .rotate }
        await settle()
        let kept = statusBar.buttons.first
        monitor.edit { $0.rotationSeconds = 10; $0.shown = [.cpu, .net] }
        check("changing gauges keeps the menu bar item, and so its place", kept != nil && kept === statusBar.buttons.first)
        monitor.edit { $0.layout = .split }
        await settle()
        panel.toggle(at: statusBar.buttons.last, page: .network)
        monitor.edit { $0.shown = [.cpu, .ram, .net] }
        await settle(1)
        check("the panel stays open while its item is replaced", panel.isVisible)
        if let button = statusBar.buttons.last { press(button, .leftMouseDown) }
        await settle()
        check("one click still closes the panel after its item was replaced", !panel.isVisible)

        let seen = SeenMenu()
        let token = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { note in
            nonisolated(unsafe) let opened = note.object as? NSMenu
            MainActor.assumeIsolated { seen.menu = opened }
        }
        // An open menu runs its own event loop, so the timer that closes it has to run there too.
        RunLoop.main.add(Timer(timeInterval: 0.8, repeats: false) { _ in MainActor.assumeIsolated { seen.menu?.cancelTracking() } }, forMode: .common)
        if let button = statusBar.buttons.first { press(button, .rightMouseDown) }
        await settle(1.4)
        NotificationCenter.default.removeObserver(token)
        check("right click opens the menu", seen.menu?.items.contains { $0.title.hasPrefix("Quit") } == true && !panel.isVisible)

        monitor.edit { $0.textSize = Prefs.textSizes[0] }
        let screen2 = ScreenController(monitor: monitor, inWindow: true), window = MonitorWindow(controller: screen2)
        window.setFrameAutosaveName("")
        window.setContentSize(window.contentMinSize)
        screen2.view.pointSize = CGFloat(Prefs.textSizes.last ?? 18)
        window.applyLimits()
        check("a small window grows with the text", screen2.view.capacity.columns >= Screen.minimumWidth && screen2.view.capacity.rows >= Screen.minimumHeight)

        panel.toggle(at: statusBar.buttons.first, page: .overview)
        for size in Prefs.textSizes {
            monitor.edit { $0.textSize = size }
            for page in Page.allCases { screen.go(page) }
            await settle(0.1)
            check("\(size) pt: panel fits the screen", NSScreen.screens.contains { $0.visibleFrame.insetBy(dx: -1, dy: -1).contains(panel.frame) })
        }
        panel.dismiss()

        monitor.edit { $0 = Prefs(); $0.sampleInterval = 0.5 }
        let center = NSWorkspace.shared.notificationCenter
        center.post(name: NSWorkspace.willSleepNotification, object: nil)
        await settle(0.3)
        let asleep = monitor.latest?.time
        await settle(2)
        check("sampling stops for sleep", monitor.latest?.time == asleep)
        center.post(name: NSWorkspace.didWakeNotification, object: nil)
        await settle(1.5)
        check("sampling resumes on wake", (monitor.latest?.time ?? 0) > (asleep ?? .infinity))

        monitor.edit { $0.shown = [] }
        await settle()
        check("with every gauge off there is still an item to click", statusBar.buttons.first?.image != nil)
        monitor.edit { $0 = saved }
        print(failures == 0 ? "PASSED" : "\(failures) FAILED")
        fflush(stdout)
        exit(failures == 0 ? 0 : 1)
    }
}
@MainActor private final class SeenMenu { var menu: NSMenu? }
#endif
