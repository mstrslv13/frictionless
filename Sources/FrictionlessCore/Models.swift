import Foundation

/// One reading of every sensor. Values that could not be read are `nil`, never zero,
/// so the interface can say "n/a" instead of inventing a number.
public struct Snapshot: Sendable, Equatable {
    /// Seconds since boot, excluding sleep. The same clock the kernel's CPU ticks run on.
    public var time: Double
    public var date: Date
    /// Seconds covered by the rates in this snapshot. Zero for the first one.
    public var interval: Double
    public var host: HostInfo
    /// Wall-clock seconds since boot, including sleep.
    public var uptime: Double
    public var cpu: CPUReading?
    public var memory: MemoryReading?
    public var gpus: [GPUReading]
    public var disk: DiskReading
    public var network: NetworkReading
    public var power: PowerReading

    public init(time: Double, date: Date, interval: Double, host: HostInfo, uptime: Double,
                cpu: CPUReading?, memory: MemoryReading?, gpus: [GPUReading], disk: DiskReading,
                network: NetworkReading, power: PowerReading) {
        self.time = time; self.date = date; self.interval = interval; self.host = host
        self.uptime = uptime; self.cpu = cpu; self.memory = memory; self.gpus = gpus
        self.disk = disk; self.network = network; self.power = power
    }
}

public struct HostInfo: Sendable, Equatable {
    public var chip: String
    public var model: String
    public var osVersion: String
    public var physicalCores: Int
    public var logicalCores: Int
    /// One letter per logical core, for example "E" or "P". Empty when the Mac has one kind of core.
    public var coreKinds: [String]
    public var memoryBytes: UInt64

    public init(chip: String, model: String, osVersion: String, physicalCores: Int, logicalCores: Int,
                coreKinds: [String], memoryBytes: UInt64) {
        self.chip = chip; self.model = model; self.osVersion = osVersion
        self.physicalCores = physicalCores; self.logicalCores = logicalCores
        self.coreKinds = coreKinds; self.memoryBytes = memoryBytes
    }

    /// "8P+4E", or "8 cores" when the cores are all alike.
    public var coreSummary: String {
        guard !coreKinds.isEmpty else {
            return physicalCores == logicalCores ? "\(logicalCores) cores" : "\(physicalCores)c/\(logicalCores)t"
        }
        var counts: [(String, Int)] = []
        for kind in coreKinds {
            if let i = counts.firstIndex(where: { $0.0 == kind }) { counts[i].1 += 1 } else { counts.append((kind, 1)) }
        }
        // Faster clusters first, efficiency cores last.
        return counts.sorted { a, b in (a.0 == "E" ? 1 : 0, a.0) < (b.0 == "E" ? 1 : 0, b.0) }
            .map { "\($0.1)\($0.0)" }.joined(separator: "+")
    }
}

public struct CPUReading: Sendable, Equatable {
    public var user: Double
    public var system: Double
    public var idle: Double
    public var cores: [Double]
    public var load1: Double
    public var load5: Double
    public var load15: Double
    public var processes: Int?
    public var threads: Int?
    public var total: Double { user + system }

    public init(user: Double, system: Double, idle: Double, cores: [Double], load1: Double, load5: Double,
                load15: Double, processes: Int?, threads: Int?) {
        self.user = user; self.system = system; self.idle = idle; self.cores = cores
        self.load1 = load1; self.load5 = load5; self.load15 = load15
        self.processes = processes; self.threads = threads
    }
}

public enum PressureLevel: Int, Sendable, Equatable {
    case normal = 1, warning = 2, critical = 4
    public var label: String {
        switch self { case .normal: "normal"; case .warning: "warning"; case .critical: "CRITICAL" }
    }
}

public struct MemoryReading: Sendable, Equatable {
    public var total: UInt64
    public var app: UInt64
    public var wired: UInt64
    public var compressed: UInt64
    public var cached: UInt64
    public var free: UInt64
    public var swapUsed: UInt64
    public var swapTotal: UInt64
    public var pressure: PressureLevel?
    /// How far memory has been squeezed by the compressor. 2.0 means two pages stored in the space of one.
    public var compressionRatio: Double?
    public var swapInRate: Double
    public var swapOutRate: Double
    /// Activity Monitor's "Memory Used": app + wired + compressed.
    public var used: UInt64 { min(app + wired + compressed, total) }
    public var available: UInt64 { total - used }
    public var usedPercent: Double { total > 0 ? Double(used) / Double(total) * 100 : 0 }

    public init(total: UInt64, app: UInt64, wired: UInt64, compressed: UInt64, cached: UInt64, free: UInt64,
                swapUsed: UInt64, swapTotal: UInt64, pressure: PressureLevel?, compressionRatio: Double?,
                swapInRate: Double, swapOutRate: Double) {
        self.total = total; self.app = app; self.wired = wired; self.compressed = compressed
        self.cached = cached; self.free = free; self.swapUsed = swapUsed; self.swapTotal = swapTotal
        self.pressure = pressure; self.compressionRatio = compressionRatio
        self.swapInRate = swapInRate; self.swapOutRate = swapOutRate
    }
}

public struct GPUReading: Sendable, Equatable {
    public var name: String
    public var cores: Int?
    public var device: Double
    public var renderer: Double?
    public var tiler: Double?
    public var memoryInUse: UInt64?
    public var memoryAllocated: UInt64?

    public init(name: String, cores: Int?, device: Double, renderer: Double?, tiler: Double?,
                memoryInUse: UInt64?, memoryAllocated: UInt64?) {
        self.name = name; self.cores = cores; self.device = device; self.renderer = renderer
        self.tiler = tiler; self.memoryInUse = memoryInUse; self.memoryAllocated = memoryAllocated
    }
}

public struct VolumeReading: Sendable, Equatable {
    public var name: String
    public var path: String
    public var total: UInt64
    /// Bytes free on the device right now, as `df` reports them.
    public var free: UInt64
    /// Extra space macOS would reclaim on demand. Finder adds this to "Available".
    public var purgeable: UInt64
    public var isLocal: Bool
    public var available: UInt64 { min(free + purgeable, total) }
    public var used: UInt64 { total - available }
    public var usedPercent: Double { total > 0 ? Double(used) / Double(total) * 100 : 0 }

    public init(name: String, path: String, total: UInt64, free: UInt64, purgeable: UInt64, isLocal: Bool) {
        self.name = name; self.path = path; self.total = total
        self.free = min(free, total); self.purgeable = purgeable; self.isLocal = isLocal
    }
}

public struct DiskReading: Sendable, Equatable {
    public var readRate: Double?
    public var writeRate: Double?
    public var readOps: Double?
    public var writeOps: Double?
    public var sessionRead: UInt64
    public var sessionWritten: UInt64
    public var volumes: [VolumeReading]
    public var boot: VolumeReading? { volumes.first { $0.path == "/" } }

    public init(readRate: Double?, writeRate: Double?, readOps: Double?, writeOps: Double?,
                sessionRead: UInt64, sessionWritten: UInt64, volumes: [VolumeReading]) {
        self.readRate = readRate; self.writeRate = writeRate; self.readOps = readOps; self.writeOps = writeOps
        self.sessionRead = sessionRead; self.sessionWritten = sessionWritten; self.volumes = volumes
    }
}

public struct InterfaceReading: Sendable, Equatable {
    public var id: String
    public var label: String
    public var address: String?
    public var inRate: Double
    public var outRate: Double
    public var linkSpeed: UInt64?
    /// VPN tunnels are listed but not added to the totals: their traffic already crosses a physical port.
    public var isTunnel: Bool

    public init(id: String, label: String, address: String?, inRate: Double, outRate: Double,
                linkSpeed: UInt64?, isTunnel: Bool) {
        self.id = id; self.label = label; self.address = address; self.inRate = inRate
        self.outRate = outRate; self.linkSpeed = linkSpeed; self.isTunnel = isTunnel
    }
}

public struct NetworkReading: Sendable, Equatable {
    public var inRate: Double?
    public var outRate: Double?
    public var sessionIn: UInt64
    public var sessionOut: UInt64
    public var primary: String?
    public var router: String?
    public var interfaces: [InterfaceReading]
    public var primaryAddress: String? { interfaces.first { $0.id == primary }?.address }

    public init(inRate: Double?, outRate: Double?, sessionIn: UInt64, sessionOut: UInt64,
                primary: String?, router: String?, interfaces: [InterfaceReading]) {
        self.inRate = inRate; self.outRate = outRate; self.sessionIn = sessionIn; self.sessionOut = sessionOut
        self.primary = primary; self.router = router; self.interfaces = interfaces
    }
}

public enum ThermalLevel: Int, Sendable, Equatable {
    case nominal, fair, serious, critical
    public var label: String {
        switch self { case .nominal: "nominal"; case .fair: "fair"; case .serious: "SERIOUS"; case .critical: "CRITICAL" }
    }
}

public struct BatteryReading: Sendable, Equatable {
    public var percent: Double
    public var isCharging: Bool
    public var onAC: Bool
    public var minutesRemaining: Int?
    public var cycles: Int?
    public var healthPercent: Double?
    public var celsius: Double?

    public init(percent: Double, isCharging: Bool, onAC: Bool, minutesRemaining: Int?, cycles: Int?,
                healthPercent: Double?, celsius: Double?) {
        self.percent = percent; self.isCharging = isCharging; self.onAC = onAC
        self.minutesRemaining = minutesRemaining; self.cycles = cycles
        self.healthPercent = healthPercent; self.celsius = celsius
    }
}

public struct PowerReading: Sendable, Equatable {
    /// Power the whole Mac is drawing, from its own power telemetry. Not every Mac reports it.
    public var systemWatts: Double?
    public var adapterWatts: Double?
    /// Seconds since the Mac last refreshed its power telemetry. It does so about once a minute, not on demand.
    public var age: Double?
    public var battery: BatteryReading?
    public var thermal: ThermalLevel
    public var lowPowerMode: Bool

    public init(systemWatts: Double?, adapterWatts: Double?, age: Double? = nil, battery: BatteryReading?, thermal: ThermalLevel, lowPowerMode: Bool) {
        self.systemWatts = systemWatts; self.adapterWatts = adapterWatts; self.age = age; self.battery = battery
        self.thermal = thermal; self.lowPowerMode = lowPowerMode
    }
}
