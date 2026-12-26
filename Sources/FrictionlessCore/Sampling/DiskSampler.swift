import Foundation
@preconcurrency import Darwin
import IOKit

struct DiskSampler {
    private var bytesRead = CounterSet(), bytesWritten = CounterSet()
    private var reads = CounterSet(), writes = CounterSet()
    private var virtualDisk: [String: Bool] = [:]
    private var hasBaseline = false
    private var sessionRead: UInt64 = 0, sessionWritten: UInt64 = 0

    mutating func reset() {
        bytesRead.reset(); bytesWritten.reset(); reads.reset(); writes.reset(); hasBaseline = false
    }

    mutating func sample(elapsed: Double, volumes: [VolumeReading]) -> DiskReading {
        var br: [String: UInt64] = [:], bw: [String: UInt64] = [:], r: [String: UInt64] = [:], w: [String: UInt64] = [:]
        Registry.forEach("IOBlockStorageDriver") { entry in
            let id = Registry.id(entry)
            let isVirtual = virtualDisk[id] ?? {
                let info = Registry.inherited(entry, "Protocol Characteristics") as? [String: Any]
                return info?["Physical Interconnect"] as? String == "Virtual Interface"
            }()
            virtualDisk[id] = isVirtual
            // A mounted disk image is a file on a real disk, so counting both would double the traffic.
            guard !isVirtual, let stats = Registry.property(entry, "Statistics") as? [String: Any] else { return }
            br[id] = Registry.u64(stats["Bytes (Read)"]); bw[id] = Registry.u64(stats["Bytes (Write)"])
            r[id] = Registry.u64(stats["Operations (Read)"]); w[id] = Registry.u64(stats["Operations (Write)"])
        }
        virtualDisk = virtualDisk.filter { br[$0.key] != nil || $0.value }

        func total(_ d: [String: UInt64]) -> UInt64 { d.values.reduce(0, +) }
        let dr = total(bytesRead.deltas(br)), dw = total(bytesWritten.deltas(bw))
        let or = total(reads.deltas(r)), ow = total(writes.deltas(w))
        let valid = hasBaseline && elapsed > 0 && !br.isEmpty
        hasBaseline = true
        if valid { sessionRead += dr; sessionWritten += dw }
        return DiskReading(readRate: valid ? Double(dr) / elapsed : nil, writeRate: valid ? Double(dw) / elapsed : nil,
                           readOps: valid ? Double(or) / elapsed : nil, writeOps: valid ? Double(ow) / elapsed : nil,
                           sessionRead: sessionRead, sessionWritten: sessionWritten, volumes: volumes)
    }
}

/// Volume capacity, read away from the main sampling loop.
///
/// `MNT_NOWAIT` returns what the kernel already knows, so an unreachable network share
/// can never hang the app. The purgeable figure asks a system service, so it runs on its own queue.
final class VolumeSampler: @unchecked Sendable {
    private let lock = NSLock()
    private var purgeable: UInt64 = 0
    private var bootName = "Macintosh HD"
    private var refreshing = false
    private var lastRefresh = -Double.infinity
    private let queue = DispatchQueue(label: "mstrslv.FrictionlessMonitor.purgeable", qos: .utility)

    func sample(now: Double) -> [VolumeReading] {
        refreshPurgeable(now: now)
        lock.lock(); let extra = purgeable, rootName = bootName; lock.unlock()

        let capacity = Int(getfsstat(nil, 0, MNT_NOWAIT)) + 8
        guard capacity > 8 else { return [] }
        let buffer = UnsafeMutablePointer<FSStat>.allocate(capacity: capacity)
        defer { buffer.deallocate() }
        let count = Int(getfsstat(buffer, Int32(capacity * MemoryLayout<FSStat>.stride), MNT_NOWAIT))
        guard count > 0 else { return [] }

        var volumes: [VolumeReading] = []
        for i in 0..<min(count, capacity) {
            let fs = buffer[i]
            let path = Kernel.string(tuple: fs.f_mntonname)
            let isRoot = path == "/"
            guard isRoot || fs.f_flags & UInt32(MNT_DONTBROWSE) == 0 else { continue }
            let block = UInt64(fs.f_bsize)
            guard let total = Self.bytes(UInt64(fs.f_blocks), block), total > 0 else { continue }
            volumes.append(VolumeReading(
                name: isRoot ? rootName : (path as NSString).lastPathComponent, path: path, total: total,
                free: Self.bytes(UInt64(fs.f_bavail), block) ?? 0, purgeable: isRoot ? extra : 0,
                isLocal: fs.f_flags & UInt32(MNT_LOCAL) != 0))
        }
        return volumes.sorted { a, b in
            (a.path == "/" ? 0 : a.isLocal ? 1 : 2, a.name.lowercased()) < (b.path == "/" ? 0 : b.isLocal ? 1 : 2, b.name.lowercased())
        }
    }

    /// Some network and virtual volumes report nonsense sizes, so this must not trap. `nil` when it can't be real.
    static func bytes(_ blocks: UInt64, _ size: UInt64) -> UInt64? {
        let (value, overflow) = blocks.multipliedReportingOverflow(by: size)
        return overflow ? nil : value
    }

    private func refreshPurgeable(now: Double) {
        lock.lock()
        let due = !refreshing && now - lastRefresh >= 30
        if due { refreshing = true; lastRefresh = now }
        lock.unlock()
        guard due else { return }
        queue.async { [self] in
            var url = URL(fileURLWithPath: "/")
            url.removeAllCachedResourceValues()
            let values = try? url.resourceValues(forKeys: [.volumeNameKey, .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
            let important = UInt64(max(values?.volumeAvailableCapacityForImportantUsage ?? 0, 0))
            let free = UInt64(max(values?.volumeAvailableCapacity ?? 0, 0))
            lock.lock()
            purgeable = important > free ? important - free : 0
            if let name = values?.volumeName { bootName = name }
            refreshing = false
            lock.unlock()
        }
    }
}
