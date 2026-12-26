import Foundation
import FrictionlessCore

/// A believable Mac at work, generated from a fixed seed so artwork is reproducible
/// and shows nobody's real addresses or disks. Lives outside the app: the product never shows made-up data.
struct Demo {
    static let zone = TimeZone(identifier: "America/Los_Angeles")!
    private(set) var history = History()
    private(set) var latest: Snapshot!
    /// Starts early enough that every graph is already full at time zero.
    static let lead = 300
    private var t = Double(-Demo.lead)
    private var seed: UInt64 = 0x5EED
    private var coreBias = (0..<12).map { $0 < 4 ? 0.55 : max(0.95 - Double($0 - 4) * 0.11, 0.12) }
    private var sessionIn: UInt64 = 8_412_000_000, sessionOut: UInt64 = 1_934_000_000
    private var sessionRead: UInt64 = 96_300_000_000, sessionWritten: UInt64 = 41_800_000_000
    let start = 1_798_133_730.0

    private mutating func noise() -> Double {
        seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
        return Double(seed % 100_000) / 100_000
    }

    /// Rises quickly and decays, like a build kicking off.
    private func burst(_ t: Double, at: Double, rise: Double, hold: Double, fall: Double) -> Double {
        let x = t - at
        if x < 0 { return 0 }
        if x < rise { return x / rise }
        if x < rise + hold { return 1 }
        return exp(-(x - rise - hold) / fall)
    }

        mutating func step(_ dt: Double = 1) {
        t += dt
        let build = max(burst(t, at: -96, rise: 5, hold: 31, fall: 9), burst(t, at: 40, rise: 5, hold: 46, fall: 9), burst(t, at: 178, rise: 4, hold: 62, fall: 8), burst(t, at: 352, rise: 4, hold: 30, fall: 9))
        let ripple = 0.5 + 0.5 * sin(t / 9) * sin(t / 4.3)
        let load = min(0.07 + 0.05 * ripple + build * (0.66 + 0.16 * ripple) + noise() * 0.05, 0.99)
        let system = load * (0.24 + noise() * 0.05)
        let cores = coreBias.map { bias in min(max(load * (0.45 + bias) + (noise() - 0.5) * 0.14, 0.004), 1) * 100 }
        let gpu = min(0.05 + 0.32 * burst(t, at: 110, rise: 12, hold: 45, fall: 20) + 0.52 * burst(t, at: 262, rise: 10, hold: 60, fall: 25) + 0.05 * ripple + noise() * 0.03, 0.98)
        let gib = 1_073_741_824.0
        let app = (20.4 + 4.6 * min((t + 300) / 720, 1) + 1.8 * build) * gib, wired = 3.42 * gib, compressed = (1.1 + 0.9 * min((t + 300) / 800, 1)) * gib, cached = 11.6 * gib
        let read = 2.4e6 * noise() + build * 412e6 * (0.45 + 0.55 * noise()), write = 1.1e6 * noise() + build * 188e6 * (0.3 + 0.7 * noise())
        let pull = burst(t, at: 18, rise: 3, hold: 34, fall: 5) + burst(t, at: 188, rise: 4, hold: 84, fall: 6)
        let down = 14e3 + 60e3 * noise() + pull * 84e6 * (0.72 + 0.28 * ripple + 0.1 * noise()), up = 9e3 + 40e3 * noise() + pull * 3.1e6 * (0.6 + 0.4 * noise())
        sessionIn += UInt64(down * dt); sessionOut += UInt64(up * dt); sessionRead += UInt64(read * dt); sessionWritten += UInt64(write * dt)
        let watts = 9.2 + load * 41 + gpu * 28 + noise() * 1.2
        latest = Snapshot(
            time: 260_000 + t, date: Date(timeIntervalSince1970: start + t), interval: dt,
            host: HostInfo(chip: "Apple M4 Pro", model: "Mac16,8", osVersion: "26.2", physicalCores: 12, logicalCores: 12,
                           coreKinds: Array(repeating: "E", count: 4) + Array(repeating: "P", count: 8), memoryBytes: 48 * 1_073_741_824),
            uptime: 273_120 + t,
            cpu: CPUReading(user: (load - system) * 100, system: system * 100, idle: (1 - load) * 100, cores: cores,
                            load1: 1.4 + build * 9.3 + ripple * 0.3, load5: 3.92, load15: 2.87, processes: 612 + Int(build * 48), threads: 3204 + Int(build * 420)),
            memory: MemoryReading(total: 48 * 1_073_741_824, app: UInt64(app), wired: UInt64(wired), compressed: UInt64(compressed), cached: UInt64(cached),
                                  free: UInt64(max(48 * gib - app - wired - compressed - cached, 0)), swapUsed: 0, swapTotal: 0, pressure: .normal, compressionRatio: 2.61, swapInRate: 0, swapOutRate: 0),
            gpus: [GPUReading(name: "Apple M4 Pro", cores: 16, device: (gpu * 100).rounded(), renderer: (gpu * 97).rounded(), tiler: (gpu * 88).rounded(),
                              memoryInUse: UInt64((0.9 + gpu * 3.4) * gib), memoryAllocated: UInt64(5.2 * gib))],
            disk: DiskReading(readRate: read, writeRate: write, readOps: read / 41_000, writeOps: write / 52_000, sessionRead: sessionRead, sessionWritten: sessionWritten, volumes: [
                VolumeReading(name: "Macintosh HD", path: "/", total: 994_662_584_320, free: 301_400_000_000, purgeable: 41_800_000_000, isLocal: true),
                VolumeReading(name: "Projects", path: "/Volumes/Projects", total: 2_000_398_934_016, free: 1_212_000_000_000, purgeable: 0, isLocal: true),
                VolumeReading(name: "Backup", path: "/Volumes/Backup", total: 4_000_787_030_016, free: 1_536_000_000_000, purgeable: 0, isLocal: true)]),
            network: NetworkReading(inRate: down, outRate: up, sessionIn: sessionIn, sessionOut: sessionOut, primary: "en0", router: "192.168.1.1", interfaces: [
                InterfaceReading(id: "en0", label: "Wi-Fi", address: "192.168.1.24", inRate: down, outRate: up, linkSpeed: 1_200_000_000, isTunnel: false),
                InterfaceReading(id: "utun4", label: "VPN", address: "10.8.0.2", inRate: down * 0.04, outRate: up * 0.1, linkSpeed: nil, isTunnel: true)]),
            power: PowerReading(systemWatts: watts, adapterWatts: watts + 11, age: t.truncatingRemainder(dividingBy: 60), battery: BatteryReading(percent: min(81 + t / 90, 100), isCharging: true, onAC: true, minutesRemaining: 38,
                                cycles: 64, healthPercent: 98.6, celsius: 31.4), thermal: .nominal, lowPowerMode: false))
        history.append(latest)
    }
}
