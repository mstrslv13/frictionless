import AppKit
import FrictionlessCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var monitor: Monitor!
    private var statusBar: StatusBar!
    private var panel: DropPanel!
    private var panelScreen: ScreenController!
    private var window: MonitorWindow?
    private var windowScreen: ScreenController?
    private var hotkey: Hotkey!

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Two copies would mean two sets of menu bar items. The one already running wins.
        guard isOnlyCopy() else { NSApp.terminate(nil); return }

        monitor = Monitor()
        monitor.notifier.activate(alertsOn: monitor.prefs.alerts)
        NSApp.mainMenu = makeMainMenu()

        panelScreen = ScreenController(monitor: monitor, inWindow: false)
        panel = DropPanel(controller: panelScreen)
        panelScreen.onClose = { [weak self] in self?.panel.dismiss() }
        panelScreen.onOpenWindow = { [weak self] page in
            self?.panel.dismiss()
            self?.showWindow(page: page)
        }

        statusBar = StatusBar(monitor: monitor)
        statusBar.onClick = { [weak self] button, page in self?.panel.toggle(at: button, page: page) }
        statusBar.makeMenu = { [weak self] in self?.makeContextMenu() ?? NSMenu() }

        hotkey = Hotkey { [weak self] in
            guard let self else { return }
            self.panel.toggle(at: self.statusBar.firstButton, page: self.panelScreen.page)
        }
        monitor.observe { [weak self] in self?.applyPrefs() }
        applyPrefs()
        monitor.start()

        #if DEBUG
        if SelfTest.isRequested {
            Task { await SelfTest(monitor: monitor, statusBar: statusBar, panel: panel, screen: panelScreen).run() }
            return
        }
        #endif

        // A menu bar app that opens silently looks broken, so show the window the first time.
        if !UserDefaults.standard.bool(forKey: "welcomed") {
            UserDefaults.standard.set(true, forKey: "welcomed")
            showWindow(page: .overview)
        }
    }

    /// Hands over to a running copy of this same build. For any other build it says so and waits, because
    /// quitting without a word would look like a failed launch, and the sandbox can't quit the other copy itself.
    private func isOnlyCopy() -> Bool {
        #if DEBUG
        if SelfTest.isRequested { return true }
        #endif
        func build(_ bundle: Bundle?) -> String? {
            guard let info = bundle?.infoDictionary, let version = info["CFBundleShortVersionString"] as? String,
                  let number = info["CFBundleVersion"] as? String else { return nil }
            return "\(version) (\(number))"
        }
        guard let id = Bundle.main.bundleIdentifier else { return true }
        while let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0 != .current && !$0.isTerminated }) {
            let running = build(other.bundleURL.flatMap(Bundle.init(url:)))
            if let url = other.bundleURL, let running, running == build(.main) {
                NSWorkspace.shared.open(url)
                return false
            }
            let alert = NSAlert()
            alert.messageText = "Another version of Frictionless Monitor is running"
            alert.informativeText = "Quit \(running.map { "version \($0)" } ?? "the other copy") from its menu bar item, then click Continue."
            alert.addButton(withTitle: "Continue")
            alert.addButton(withTitle: "Cancel")
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() != .alertFirstButtonReturn { return false }
        }
        return true
    }

    /// Opening the app again always gets you a window, even if the notch hides the menu bar item.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindow(page: nil)
        return false
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    private var appliedTextSize = 0
    private func applyPrefs() {
        let prefs = monitor.prefs
        hotkey.isEnabled = prefs.hotkey
        window?.level = prefs.keepOnTop ? .floating : .normal
        if panel.isVisible { panel.reanchor(to: statusBar.buttons) }
        if prefs.textSize != appliedTextSize {
            appliedTextSize = prefs.textSize
            // The screens may hear about the change after this does, and the sizes below depend on it.
            panelScreen.view.pointSize = CGFloat(prefs.textSize)
            windowScreen?.view.pointSize = CGFloat(prefs.textSize)
            if panel.isVisible { panel.fit() }
            window?.applyLimits()
        }
    }

    private func showWindow(page: Page?) {
        if window == nil {
            let screen = ScreenController(monitor: monitor, inWindow: true)
            let window = MonitorWindow(controller: screen)
            screen.onClose = { [weak window] in window?.close() }
            window.level = monitor.prefs.keepOnTop ? .floating : .normal
            self.window = window
            windowScreen = screen
        }
        window?.show(page: page)
    }

    // MARK: Menus

    private func makeContextMenu() -> NSMenu {
        let menu = NSMenu()
        for (i, page) in Page.monitors.enumerated() {
            let item = NSMenuItem(title: page.name, action: #selector(openPage(_:)), keyEquivalent: "")
            item.tag = i
            item.target = self
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(item("Settings...", #selector(openSettings), ""))
        menu.addItem(item("Help", #selector(openHelp), ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Frictionless Monitor", action: #selector(NSApplication.terminate(_:)), keyEquivalent: ""))
        return menu
    }

    /// Never visible, because the app has no menu bar of its own, but it is what makes ⌘W, ⌘C, ⌘, and ⌘Q work.
    private func makeMainMenu() -> NSMenu {
        let main = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) {
            let holder = NSMenuItem(), menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            holder.submenu = menu
            main.addItem(holder)
        }
        add("Frictionless Monitor", [item("Settings...", #selector(openSettings), ","),
                                     NSMenuItem(title: "Quit Frictionless Monitor", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")])
        add("Edit", [item("Copy Screen", #selector(copyScreen), "c")])
        add("Window", [NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"),
                       NSMenuItem(title: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")])
        return main
    }

    private func item(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private var activeScreen: ScreenController { window?.isKeyWindow == true ? windowScreen ?? panelScreen : panelScreen }

    @objc private func openPage(_ sender: NSMenuItem) { showWindow(page: Page.monitors[sender.tag]) }
    @objc private func openHelp() { showWindow(page: .help) }
    @objc private func copyScreen() { activeScreen.perform(.copyText) }
    @objc private func openSettings() {
        if panel.isVisible { panelScreen.go(.settings) } else { showWindow(page: .settings) }
    }
}
