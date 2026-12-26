import Foundation

/// Reads every sensor off the main thread and hands back one immutable snapshot.
public actor Sampler {
    private var processor = ProcessorSampler()
    private var memory = MemorySampler()
    private let gpu = GPUSampler()
    private var disk = DiskSampler()
    private let volumes = VolumeSampler()
    private var network = NetworkSampler()
    private var power = PowerSampler()
    private let host = ProcessorSampler.hostInfo()
    private var lastTime: Double?

    public init() {}

    /// Forgets the previous counters. Called on wake, so the time asleep never shows up as a spike.
    public func rebase() {
        processor.reset(); memory.reset(); disk.reset(); network.reset()
        lastTime = nil
    }

    public func sample() -> Snapshot {
        let now = Kernel.uptimeSeconds()
        let elapsed = lastTime.map { now - $0 } ?? 0
        lastTime = now
        let date = Date()
        return Snapshot(time: now, date: date, interval: elapsed, host: host,
                        uptime: Kernel.bootTime().map { date.timeIntervalSince1970 - $0 } ?? now,
                        cpu: processor.sample(), memory: memory.sample(elapsed: elapsed), gpus: gpu.sample(),
                        disk: disk.sample(elapsed: elapsed, volumes: volumes.sample(now: now)),
                        network: network.sample(elapsed: elapsed, now: now), power: power.sample())
    }
}
