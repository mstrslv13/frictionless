import Foundation

/// Turns ever-growing kernel counters into deltas without ever trapping or spiking.
///
/// Counters are tracked per source (a disk, a network port), so a source that appears,
/// disappears or resets contributes nothing for that tick instead of a bogus jump.
public struct CounterSet: Sendable {
    private var previous: [String: UInt64] = [:]
    public init() {}

    public mutating func deltas(_ current: [String: UInt64]) -> [String: UInt64] {
        var result: [String: UInt64] = [:]
        for (key, now) in current {
            guard let before = previous[key] else { result[key] = 0; continue }
            result[key] = now >= before ? now - before : 0
        }
        previous = current
        return result
    }

    public mutating func reset() { previous.removeAll() }
}

public struct CPUTicks: Sendable, Equatable {
    public var user: UInt32, system: UInt32, idle: UInt32, nice: UInt32
    public init(user: UInt32, system: UInt32, idle: UInt32, nice: UInt32) {
        self.user = user; self.system = system; self.idle = idle; self.nice = nice
    }
}

public enum CPUMath {
    public struct Result: Sendable, Equatable {
        public var user: Double, system: Double, idle: Double
        public var cores: [Double]
    }

    /// The kernel keeps ticks in 32 bits, which wrap on long uptimes. `&-` yields the right
    /// difference across a wrap; plain subtraction (v1) crashes.
    public static func usage(from old: [CPUTicks], to new: [CPUTicks]) -> Result? {
        guard !new.isEmpty, old.count == new.count else { return nil }
        var user: UInt64 = 0, system: UInt64 = 0, idle: UInt64 = 0
        var cores: [Double] = []
        cores.reserveCapacity(new.count)
        for (a, b) in zip(old, new) {
            let u = UInt64(b.user &- a.user) + UInt64(b.nice &- a.nice)
            let s = UInt64(b.system &- a.system)
            let i = UInt64(b.idle &- a.idle)
            user += u; system += s; idle += i
            let sum = u + s + i
            cores.append(sum > 0 ? Double(u + s) / Double(sum) * 100 : 0)
        }
        let total = Double(user + system + idle)
        guard total > 0 else { return nil }
        return Result(user: Double(user) / total * 100, system: Double(system) / total * 100,
                      idle: Double(idle) / total * 100, cores: cores)
    }
}
