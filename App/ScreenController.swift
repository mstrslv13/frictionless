import AppKit
import FrictionlessCore
import FrictionlessUI

/// Drives one terminal screen: keeps its page and cursor, turns keys and clicks into actions.
/// The menu bar panel and the window each have their own.
@MainActor
final class ScreenController {
    let view: TerminalView
    private let monitor: Monitor
    private var state = ViewState()
    private var frozen: (Snapshot?, History)?
    private var toastTask: Task<Void, Never>?
    var isVisible: () -> Bool = { false }
    var onClose: () -> Void = {}
    var onOpenWindow: (Page) -> Void = { _ in }

    init(monitor: Monitor, inWindow: Bool) {
        self.monitor = monitor
        view = TerminalView(pointSize: CGFloat(monitor.prefs.textSize))
        state.inWindow = inWindow
        let info = Bundle.main.infoDictionary
        state.version = "\(info?["CFBundleShortVersionString"] as? String ?? "") (\(info?["CFBundleVersion"] as? String ?? ""))"
        view.onAction = { [weak self] in self?.perform($0) }
        view.onKey = { [weak self] in self?.key($0) ?? false }
        view.onResize = { [weak self] in self?.render() }
        monitor.observe { [weak self] in self?.update() }
    }

    var page: Page { state.page }
    func go(_ page: Page) {
        state.page = page
        state.cursor = 0
        render(force: true)
        if page == .settings, monitor.prefs.alerts { monitor.notifier.refresh { [weak self] in self?.render() } }
    }

    private func update() {
        view.pointSize = CGFloat(monitor.prefs.textSize)
        render()
    }

    func render(force: Bool = false) {
        guard force || isVisible() else { return }
        if state.page == .settings {
            state.launchAtLogin = LoginItem.status
            state.alertsBlocked = monitor.notifier.isBlocked
        }
        state.timeZone = .current
        let size = view.capacity
        view.show(Screen.render(snapshot: frozen?.0 ?? monitor.latest, history: frozen?.1 ?? monitor.history,
                                prefs: monitor.prefs, state: state, width: size.columns, height: size.rows))
        view.setAccessibilityLabel("Frictionless Monitor, \(state.page.name)")
    }

    func toast(_ text: String) {
        state.toast = text
        render()
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled else { return }
            self?.state.toast = nil
            self?.render()
        }
    }

    // MARK: Actions

    func perform(_ action: Action) {
        switch action {
        case .go(let page): go(page)
        case .adjust(let item, let step): adjust(item, by: step)
        case .move(let gauge, let step): move(gauge, by: step)
        case .selectRow(let row): state.cursor = row; render()
        case .span(let step): monitor.edit { $0.cycleWindow(by: step) }
        case .pause:
            state.paused.toggle()
            frozen = state.paused ? (monitor.latest, monitor.history) : nil
            render()
        case .copyText:
            // Copy the screen itself, not a "copied" message left over from last time.
            var clean = state
            clean.toast = nil
            let size = view.capacity
            copy(Screen.render(snapshot: frozen?.0 ?? monitor.latest, history: frozen?.1 ?? monitor.history, prefs: monitor.prefs,
                               state: clean, width: size.columns, height: size.rows).grid.text)
            toast("copied this screen as text")
        case .copyCSV:
            copy((frozen?.1 ?? monitor.history).csv(window: Double(monitor.prefs.windowMinutes) * 60))
            toast("copied the last \(monitor.prefs.windowMinutes) min as CSV")
        case .openWindow: if !state.inWindow { onOpenWindow(state.page) }
        case .close: onClose()
        case .quit: NSApp.terminate(nil)
        case .open(let link): if let url = URL(string: link.rawValue) { NSWorkspace.shared.open(url) }
        }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private var rows: [SettingID] { SettingID.all(order: monitor.prefs.order) }

    private func adjust(_ item: SettingID, by step: Int) {
        if let row = rows.firstIndex(of: item) { state.cursor = row }
        switch item {
        case .launchAtLogin:
            if let problem = LoginItem.toggle() { toast(problem) } else { render() }
        case .reset:
            monitor.edit { $0 = Prefs() }
            toast("settings reset")
        default:
            let before = monitor.prefs
            monitor.edit { $0.adjust(item, by: step) }
            if monitor.prefs == before { render() }
        }
    }

    private func move(_ gauge: Gauge, by step: Int) {
        monitor.edit { $0.move(gauge, by: step) }
        if let row = rows.firstIndex(of: .gauge(gauge)) { state.cursor = row }
        render()
    }

    // MARK: Keys

    private func key(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        switch Int(event.keyCode) {
        case 53: perform(.close); return true                                   // esc
        case 48: cycle(event.modifierFlags.contains(.shift) ? -1 : 1); return true // tab
        case 126: return arrow(vertical: -1)
        case 125: return arrow(vertical: 1)
        case 123: return arrow(horizontal: -1)
        case 124: return arrow(horizontal: 1)
        case 36, 49, 76:                                                        // return, space, enter
            guard state.page == .settings else { return true }
            adjust(rows[min(state.cursor, rows.count - 1)], by: 1); return true
        default: break
        }
        guard let key = event.charactersIgnoringModifiers else { return false }
        if let number = Int(key), Page.monitors.indices.contains(number - 1) { go(Page.monitors[number - 1]); return true }
        switch key {
        case "0": go(.overview)
        case "s", ",": go(state.page == .settings ? .overview : .settings)
        case "?", "h", "/": go(state.page == .help ? .overview : .help)
        case "w": perform(.span(1))
        case "W": perform(.span(-1))
        case "p": perform(.pause)
        case "y", "c": perform(.copyText)
        case "e": perform(.copyCSV)
        case "o": perform(.openWindow)
        case "q": perform(.close)
        case "Q": perform(.quit)
        case "j": return arrow(vertical: 1)
        case "k": return arrow(vertical: -1)
        case "K", "J":
            if state.page == .settings, case .gauge(let gauge) = rows[min(state.cursor, rows.count - 1)] { move(gauge, by: key == "K" ? -1 : 1) }
        default: return false
        }
        return true
    }

    private func cycle(_ step: Int) {
        let all = Page.monitors
        guard let i = all.firstIndex(of: state.page) else { go(.overview); return }
        go(all[(i + step + all.count) % all.count])
    }

    private func arrow(vertical: Int = 0, horizontal: Int = 0) -> Bool {
        if state.page == .settings {
            if vertical != 0 { state.cursor = (state.cursor + vertical + rows.count) % rows.count; render() }
            else {
                let item = rows[min(state.cursor, rows.count - 1)]
                if item != .reset { adjust(item, by: horizontal) }
            }
        } else if horizontal != 0 { cycle(horizontal) }
        return true
    }
}
