import Foundation

public enum Fmt {
    /// Locale-independent, so columns line up the same everywhere.
    public static func decimal(_ value: Double, _ places: Int) -> String {
        guard value.isFinite else { return "-" }
        let power = [1.0, 10, 100, 1000][min(max(places, 0), 3)]
        let scaled = (value * power).rounded()
        guard abs(scaled) < 1e15 else { return "-" }
        // Plain integer arithmetic: this runs hundreds of times a second, and `String(format:)` is slow.
        let units = Int(abs(scaled)), sign = scaled < 0 ? "-" : ""
        guard power > 1 else { return sign + String(units) }
        let fraction = String(units % Int(power))
        return sign + String(units / Int(power)) + "." + String(repeating: "0", count: min(max(places, 0), 3) - fraction.count) + fraction
    }

    public static func percent(_ value: Double?, places: Int = 1) -> String {
        guard let value, value.isFinite else { return "n/a" }
        return decimal(min(max(value, 0), 100), places) + "%"
    }

    private static func scaled(_ value: Double, step: Double, units: [String]) -> String {
        guard value.isFinite, value >= 0 else { return "n/a" }
        var v = value, unit = 0
        // Move up a unit early when rounding would otherwise print "1000 KB".
        while unit < units.count - 1, v >= step || v.rounded() >= 1000 { v /= step; unit += 1 }
        let places = unit == 0 ? 0 : v < 9.995 ? 2 : v < 99.95 ? 1 : 0
        return decimal(v, places) + " " + units[unit]
    }

    /// Disks and networks count in thousands, as Finder does.
    public static func bytes(_ value: UInt64) -> String { scaled(Double(value), step: 1000, units: ["B", "KB", "MB", "GB", "TB", "PB"]) }
    /// Memory counts in 1024s, as Activity Monitor does.
    public static func memory(_ value: UInt64) -> String { scaled(Double(value), step: 1024, units: ["B", "KB", "MB", "GB", "TB", "PB"]) }

    public static func rate(_ value: Double?, bits: Bool = false) -> String {
        guard let value else { return "n/a" }
        return bits ? scaled(value * 8, step: 1000, units: ["b/s", "Kb/s", "Mb/s", "Gb/s", "Tb/s"])
                    : scaled(value, step: 1000, units: ["B/s", "KB/s", "MB/s", "GB/s", "TB/s"])
    }

    /// A rate for graph axes: "5 MB/s" rather than "5.00 MB/s".
    public static func axisRate(_ value: Double, bits: Bool = false) -> String {
        let parts = rate(value, bits: bits).split(separator: " ")
        guard parts.count == 2, let number = Double(parts[0]) else { return rate(value, bits: bits) }
        let places = number == number.rounded() ? 0 : number * 10 == (number * 10).rounded() ? 1 : 2
        return decimal(number, places) + " " + parts[1]
    }

    public static func linkSpeed(_ bitsPerSecond: UInt64?) -> String {
        guard let b = bitsPerSecond, b > 0 else { return "-" }
        let value = Double(b), giga = value / 1e9
        return giga >= 1 ? decimal(giga, giga == giga.rounded() ? 0 : 1) + " Gb/s" : decimal(value / 1e6, 0) + " Mb/s"
    }

    public static func watts(_ value: Double?) -> String {
        guard let value else { return "n/a" }
        return decimal(value, value < 100 ? 1 : 0) + " W"
    }

    public static func uptime(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds < 1e12 else { return "-" }
        let s = Int(max(seconds, 0))
        let clock = String(format: "%02d:%02d", s / 3600 % 24, s / 60 % 60)
        return s >= 86400 ? "\(s / 86400)d \(clock)" : clock
    }

    public static func minutes(_ value: Int?) -> String {
        guard let value else { return "-" }
        return "\(value / 60)h\(String(format: "%02d", value % 60))m"
    }

    public static func clock(_ date: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.hour, .minute, .second], from: date)
        return String(format: "%02d:%02d:%02d", c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
    }

    /// Smallest of 1, 2, 5 × 10ⁿ that holds `value`, so graph scales change rarely and read cleanly.
    public static func niceCeiling(_ value: Double, floor: Double) -> Double {
        let v = max(value, floor)
        guard v.isFinite, v > 0 else { return 1 }
        let base = pow(10, (log10(v)).rounded(.down))
        for step in [1.0, 2, 5, 10] where step * base >= v * 0.999_999 { return step * base }
        return base * 10
    }
}
