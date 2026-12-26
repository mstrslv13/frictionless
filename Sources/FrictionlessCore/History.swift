import Foundation

public enum Metric: Int, CaseIterable, Sendable {
    case cpu, cpuUser, cpuSystem, gpu, memory, diskRead, diskWrite, netIn, netOut, watts

    public var csvName: String {
        switch self {
        case .cpu: "cpu_percent"; case .cpuUser: "cpu_user_percent"; case .cpuSystem: "cpu_system_percent"
        case .gpu: "gpu_percent"; case .memory: "memory_percent"
        case .diskRead: "disk_read_bytes_per_s"; case .diskWrite: "disk_write_bytes_per_s"
        case .netIn: "net_in_bytes_per_s"; case .netOut: "net_out_bytes_per_s"; case .watts: "system_watts"
        }
    }

    func value(in s: Snapshot) -> Double? {
        switch self {
        case .cpu: s.cpu?.total; case .cpuUser: s.cpu?.user; case .cpuSystem: s.cpu?.system
        case .gpu: s.gpus.map(\.device).max()
        case .memory: s.memory?.usedPercent
        case .diskRead: s.disk.readRate; case .diskWrite: s.disk.writeRate
        case .netIn: s.network.inRate; case .netOut: s.network.outRate
        case .watts: s.power.systemWatts
        }
    }
}

public struct SeriesStats: Sendable, Equatable {
    public var min: Double, mean: Double, max: Double
}

/// A fixed-size ring of recent samples. Memory use is constant however long the app runs.
public struct History: Sendable {
    public let capacity: Int
    public private(set) var count = 0
    private var head = 0
    private var times: [Double]
    private var dates: [Double]
    /// Seconds since the sample before, or 0 when it was the first after a break.
    private var steps: [Double]
    private var values: [[Double]]

    /// Large enough for an hour at the fastest rate.
    public init(capacity: Int = 7200) {
        self.capacity = capacity
        times = Array(repeating: 0, count: capacity)
        dates = Array(repeating: 0, count: capacity)
        steps = Array(repeating: 0, count: capacity)
        values = Array(repeating: Array(repeating: .nan, count: capacity), count: Metric.allCases.count)
    }

    public mutating func append(_ s: Snapshot) {
        // The clock only moves forward; ignore anything else rather than corrupt the graphs.
        if count > 0, s.time <= times[index(count - 1)] { return }
        times[head] = s.time
        dates[head] = s.date.timeIntervalSince1970
        steps[head] = s.interval
        for metric in Metric.allCases { values[metric.rawValue][head] = metric.value(in: s) ?? .nan }
        head = (head + 1) % capacity
        count = Swift.min(count + 1, capacity)
    }

    private func index(_ i: Int) -> Int { (head - count + i + capacity) % capacity }

    /// Index of the first sample at or after `time`.
    private func lowerBound(_ time: Double) -> Int {
        var low = 0, high = count
        while low < high {
            let mid = (low + high) / 2
            if times[index(mid)] < time { low = mid + 1 } else { high = mid }
        }
        return low
    }

    /// Averages samples into `columns` equal slices of the last `window` seconds.
    /// Slices are pinned to the clock, so old columns slide left without changing height.
    /// Time with no samples (asleep, not running) stays `nil` and is drawn as a gap.
    public func buckets(_ metric: Metric, columns: Int, window: Double, sampleInterval: Double) -> [Double?] {
        guard columns > 0, window > 0, count > 0 else { return Array(repeating: nil, count: Swift.max(columns, 0)) }
        let width = window / Double(columns)
        let series = values[metric.rawValue]
        let last = (times[index(count - 1)] / width).rounded(.down)
        let firstBucket = last - Double(columns - 1)
        var sums = [Double](repeating: 0, count: columns), hits = [Int](repeating: 0, count: columns)
        var newest = [Double](repeating: 0, count: columns)
        let slowest = Swift.max(sampleInterval, Prefs.intervals.max() ?? sampleInterval)
        let start = lowerBound(firstBucket * width - slowest * 2)
        // The interval may have changed since a sample was taken, so go by the one it was taken at.
        func hold(_ p: Int) -> Double { Swift.max(sampleInterval, Swift.min(steps[p], slowest)) * 1.5 }
        var held: (until: Double, value: Double)?
        for i in start..<count {
            let p = index(i), v = series[p]
            guard !v.isNaN else { continue }
            let bucket = Int((times[p] / width).rounded(.down) - firstBucket)
            if bucket < 0 { held = (times[p] + hold(p), v) } else if bucket < columns { sums[bucket] += v; hits[bucket] += 1; newest[bucket] = times[p] + hold(p) }
        }
        // When slices are narrower than the sampling interval, hold the last reading across the empty ones.
        var result = [Double?](repeating: nil, count: columns)
        for c in 0..<columns {
            if hits[c] > 0 {
                let mean = sums[c] / Double(hits[c])
                result[c] = mean
                held = (newest[c], mean)
            } else if let h = held, (firstBucket + Double(c)) * width < h.until {
                result[c] = h.value
            }
        }
        return result
    }

    public func stats(_ metric: Metric, window: Double) -> SeriesStats? {
        guard count > 0 else { return nil }
        let series = values[metric.rawValue]
        var low = Double.infinity, high = -Double.infinity, sum = 0.0, n = 0.0
        for i in lowerBound(times[index(count - 1)] - window)..<count {
            let v = series[index(i)]
            guard !v.isNaN else { continue }
            low = Swift.min(low, v); high = Swift.max(high, v); sum += v; n += 1
        }
        return n > 0 ? SeriesStats(min: low, mean: sum / n, max: high) : nil
    }

    public func csv(window: Double) -> String {
        var out = "timestamp," + Metric.allCases.map(\.csvName).joined(separator: ",") + "\n"
        guard count > 0 else { return out }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        for i in lowerBound(times[index(count - 1)] - window)..<count {
            let p = index(i)
            out += formatter.string(from: Date(timeIntervalSince1970: dates[p]))
            for metric in Metric.allCases {
                let v = values[metric.rawValue][p]
                out += "," + (v.isNaN ? "" : Fmt.decimal(v, 3))
            }
            out += "\n"
        }
        return out
    }
}
