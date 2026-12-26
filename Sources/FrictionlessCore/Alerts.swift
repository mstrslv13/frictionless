import Foundation

public struct Alert: Sendable, Equatable {
    public enum Kind: String, CaseIterable, Sendable { case cpu, memory, disk, thermal }
    public var kind: Kind
    public var title: String
    public var body: String
}

/// Decides when a condition deserves a notification: it must last, it fires once,
/// and it stays quiet until the condition has properly cleared.
public struct AlertEngine: Sendable {
    private struct State { var since: Double?; var firing = false; var lastFired = -Double.infinity }
    private var states: [Alert.Kind: State] = [:]
    public static let cooldown = 15.0 * 60

    public init() {}

    public mutating func evaluate(_ s: Snapshot, prefs: Prefs) -> [Alert] {
        guard prefs.alerts else { states.removeAll(); return [] }
        var fired: [Alert] = []

        if let cpu = s.cpu?.total {
            let limit = Double(prefs.cpuAlert)
            if check(.cpu, active: cpu >= limit, cleared: cpu < limit - 10, hold: 60, now: s.time) {
                fired.append(Alert(kind: .cpu, title: "CPU above \(prefs.cpuAlert)% for a minute", body: "Now at \(Fmt.percent(cpu))."))
            }
        }
        if let memory = s.memory, let pressure = memory.pressure {
            if check(.memory, active: pressure == .critical, cleared: pressure == .normal, hold: 10, now: s.time) {
                fired.append(Alert(kind: .memory, title: "Memory pressure is critical",
                                   body: "\(Fmt.memory(memory.used)) of \(Fmt.memory(memory.total)) in use, \(Fmt.memory(memory.swapUsed)) swapped to disk."))
            }
        }
        if let boot = s.disk.boot, boot.total > 0 {
            let free = 100 - boot.usedPercent, limit = Double(prefs.diskAlert)
            if check(.disk, active: free < limit, cleared: free > limit + 2, hold: 60, now: s.time) {
                fired.append(Alert(kind: .disk, title: "\(boot.name) is almost full", body: "\(Fmt.bytes(boot.available)) available (\(Fmt.percent(free)))."))
            }
        }
        let thermal = s.power.thermal
        if check(.thermal, active: thermal.rawValue >= ThermalLevel.serious.rawValue, cleared: thermal == .nominal, hold: 10, now: s.time) {
            fired.append(Alert(kind: .thermal, title: "This Mac is running hot", body: "macOS is slowing it down to cool off."))
        }
        return fired
    }

    private mutating func check(_ kind: Alert.Kind, active: Bool, cleared: Bool, hold: Double, now: Double) -> Bool {
        var state = states[kind] ?? State()
        defer { states[kind] = state }
        if state.firing {
            if cleared { state.firing = false; state.since = nil }
            return false
        }
        guard active else { state.since = nil; return false }
        let since = state.since ?? now
        state.since = since
        guard now - since >= hold, now - state.lastFired >= Self.cooldown else { return false }
        state.firing = true
        state.lastFired = now
        return true
    }
}
