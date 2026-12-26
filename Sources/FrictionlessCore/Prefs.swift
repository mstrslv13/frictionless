import Foundation

public enum Gauge: String, CaseIterable, Sendable {
    case cpu, gpu, ram, disk, net, power

    public var label: String {
        switch self { case .cpu: "CPU"; case .gpu: "GPU"; case .ram: "MEM"; case .disk: "DSK"; case .net: "NET"; case .power: "PWR" }
    }
    public var name: String {
        switch self { case .cpu: "CPU"; case .gpu: "GPU"; case .ram: "Memory"; case .disk: "Disk"; case .net: "Network"; case .power: "Power" }
    }
    public var page: Page {
        switch self { case .cpu: .cpu; case .gpu: .gpu; case .ram: .memory; case .disk: .disk; case .net: .network; case .power: .power }
    }
}

public struct Prefs: Sendable, Equatable {
    public enum Layout: String, CaseIterable, Sendable { case rotate, inline, split }
    public enum Amount: String, CaseIterable, Sendable { case percent, used, free }

    public var layout: Layout = .rotate
    public var order: [Gauge] = Gauge.allCases
    public var shown: Set<Gauge> = [.cpu, .ram, .disk, .net]
    public var sparkline = true
    public var rotationSeconds = 5
    public var memoryAmount: Amount = .percent
    public var diskAmount: Amount = .percent
    public var networkBits = false
    public var sampleInterval = 1.0
    public var textSize = 12
    public var windowMinutes = 5
    public var hotkey = false
    public var keepOnTop = false
    public var alerts = false
    public var cpuAlert = 90
    public var diskAlert = 10

    public static let intervals = [0.5, 1, 2, 5]
    public static let windows = [1, 5, 15, 60]
    public static let textSizes = [11, 12, 13, 15, 18]
    public static let rotations = [2, 3, 5, 10, 15, 30]
    public static let cpuAlerts = [70, 80, 90, 95]
    public static let diskAlerts = [5, 10, 15, 20]

    public init() {}

    /// Gauges for the menu bar, in the chosen order.
    public var visible: [Gauge] { order.filter(shown.contains) }

    // MARK: Storage

    public init(stored d: [String: Any]) {
        self.init()
        func pick<T: Equatable>(_ key: String, _ allowed: [T], _ fallback: T) -> T {
            (d[key] as? T).flatMap { allowed.contains($0) ? $0 : nil } ?? fallback
        }
        if d["v2"] as? Bool != true { migrate(from: d); return }
        layout = (d["layout"] as? String).flatMap(Layout.init) ?? layout
        order = Self.sanitize(order: (d["order"] as? [String])?.compactMap(Gauge.init) ?? order)
        if let raw = d["shown"] as? [String] { shown = Set(raw.compactMap(Gauge.init)) }
        sparkline = d["sparkline"] as? Bool ?? sparkline
        rotationSeconds = pick("rotationSeconds", Self.rotations, rotationSeconds)
        memoryAmount = (d["memoryAmount"] as? String).flatMap(Amount.init) ?? memoryAmount
        diskAmount = (d["diskAmount"] as? String).flatMap(Amount.init) ?? diskAmount
        networkBits = d["networkBits"] as? Bool ?? networkBits
        sampleInterval = pick("sampleInterval", Self.intervals, sampleInterval)
        textSize = pick("textSize", Self.textSizes, textSize)
        windowMinutes = pick("windowMinutes", Self.windows, windowMinutes)
        hotkey = d["hotkey"] as? Bool ?? hotkey
        keepOnTop = d["keepOnTop"] as? Bool ?? keepOnTop
        alerts = d["alerts"] as? Bool ?? alerts
        cpuAlert = pick("cpuAlert", Self.cpuAlerts, cpuAlert)
        diskAlert = pick("diskAlert", Self.diskAlerts, diskAlert)
    }

    public var stored: [String: Any] {
        ["v2": true, "layout": layout.rawValue, "order": order.map(\.rawValue),
         "shown": order.filter(shown.contains).map(\.rawValue), "sparkline": sparkline,
         "rotationSeconds": rotationSeconds, "memoryAmount": memoryAmount.rawValue, "diskAmount": diskAmount.rawValue,
         "networkBits": networkBits, "sampleInterval": sampleInterval, "textSize": textSize,
         "windowMinutes": windowMinutes, "hotkey": hotkey, "keepOnTop": keepOnTop, "alerts": alerts,
         "cpuAlert": cpuAlert, "diskAlert": diskAlert]
    }

    /// Carries a 1.x user's choices over the first time 2.0 runs.
    private mutating func migrate(from d: [String: Any]) {
        if let single = d["isSingleIconMode"] as? Bool { layout = single ? .rotate : .split }
        for (key, gauge) in [("showCPU", Gauge.cpu), ("showRAM", .ram), ("showDisk", .disk), ("showNet", .net)] {
            if d[key] as? Bool == false { shown.remove(gauge) }
        }
        if let old = d["menuOrderString"] as? String {
            order = Self.sanitize(order: old.split(separator: ",").compactMap { Gauge(rawValue: String($0)) })
        }
        if let old = d["rotationInterval"] as? Double {
            rotationSeconds = Self.rotations.min { abs(Double($0) - old) < abs(Double($1) - old) } ?? rotationSeconds
        }
        memoryAmount = (d["ramDisplayMode"] as? String).flatMap { Amount(rawValue: $0.lowercased()) } ?? memoryAmount
        diskAmount = (d["diskDisplayMode"] as? String).flatMap { Amount(rawValue: $0.lowercased()) } ?? diskAmount
    }

    /// Every gauge exactly once, whatever was stored.
    static func sanitize(order: [Gauge]) -> [Gauge] {
        var result: [Gauge] = []
        for gauge in order + Gauge.allCases where !result.contains(gauge) { result.append(gauge) }
        return result
    }

    // MARK: Editing

    public mutating func adjust(_ item: SettingID, by step: Int) {
        func next<T: Equatable>(_ values: [T], _ current: T) -> T {
            let i = values.firstIndex(of: current) ?? 0
            return values[((i + step) % values.count + values.count) % values.count]
        }
        switch item {
        case .layout: layout = next(Layout.allCases, layout)
        case .gauge(let g): if shown.contains(g) { shown.remove(g) } else { shown.insert(g) }
        case .sparkline: sparkline.toggle()
        case .rotation: rotationSeconds = next(Self.rotations, rotationSeconds)
        case .memoryAmount: memoryAmount = next(Amount.allCases, memoryAmount)
        case .diskAmount: diskAmount = next(Amount.allCases, diskAmount)
        case .networkUnit: networkBits.toggle()
        case .interval: sampleInterval = next(Self.intervals, sampleInterval)
        case .textSize: textSize = next(Self.textSizes, textSize)
        case .hotkey: hotkey.toggle()
        case .keepOnTop: keepOnTop.toggle()
        case .alerts: alerts.toggle()
        case .cpuAlert: cpuAlert = next(Self.cpuAlerts, cpuAlert)
        case .diskAlert: diskAlert = next(Self.diskAlerts, diskAlert)
        case .launchAtLogin, .reset: break // Owned by the app: these touch the system.
        }
    }

    public mutating func move(_ gauge: Gauge, by step: Int) {
        guard let i = order.firstIndex(of: gauge) else { return }
        let target = i + step
        guard order.indices.contains(target) else { return }
        order.swapAt(i, target)
    }

    public mutating func cycleWindow(by step: Int = 1) {
        let i = Self.windows.firstIndex(of: windowMinutes) ?? 0
        windowMinutes = Self.windows[((i + step) % Self.windows.count + Self.windows.count) % Self.windows.count]
    }
}

public enum SettingID: Hashable, Sendable {
    case layout, gauge(Gauge), sparkline, rotation, memoryAmount, diskAmount, networkUnit
    case interval, textSize, hotkey, keepOnTop, launchAtLogin
    case alerts, cpuAlert, diskAlert, reset

    public static func all(order: [Gauge]) -> [SettingID] {
        [.layout] + order.map(SettingID.gauge) + [.sparkline, .rotation, .memoryAmount, .diskAmount, .networkUnit,
         .interval, .textSize, .hotkey, .keepOnTop, .launchAtLogin, .alerts, .cpuAlert, .diskAlert, .reset]
    }
}

public enum Page: String, CaseIterable, Sendable {
    case overview, cpu, gpu, memory, disk, network, power, settings, help
    public static let monitors: [Page] = [.overview, .cpu, .gpu, .memory, .disk, .network, .power]

    /// How the page is named out loud and in menus.
    public var name: String {
        switch self {
        case .overview: "Overview"; case .settings: "Settings"; case .help: "Help"
        default: Gauge.allCases.first { $0.page == self }?.name ?? title
        }
    }

    public var title: String {
        switch self {
        case .overview: "ALL"; case .cpu: "CPU"; case .gpu: "GPU"; case .memory: "MEMORY"; case .disk: "DISK"
        case .network: "NETWORK"; case .power: "POWER"; case .settings: "SETTINGS"; case .help: "HELP"
        }
    }
}
