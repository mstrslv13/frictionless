import AppKit
import FrictionlessCore

/// Draws menu bar gauges: label, optional graph, number. A strip is one single-colour image,
/// so macOS can tint it for light and dark menu bars.
@MainActor
public struct GaugeStrip {
    private struct Part {
        var label: NSAttributedString, value: NSAttributedString, bars: [CGFloat?]
        static let bar: CGFloat = 1.5, gap: CGFloat = 0.5, height: CGFloat = 11, space: CGFloat = 4
        var graphWidth: CGFloat { bars.isEmpty ? 0 : CGFloat(bars.count) * (Self.bar + Self.gap) - Self.gap + Self.space }
        var width: CGFloat { ceil(label.size().width) + Self.space + graphWidth + ceil(value.size().width) }
        var key: String { label.string + value.string + bars.map { $0.map { "\($0)" } ?? "-" }.joined(separator: ",") }
    }

    private static let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    private static let labelFont = NSFont.monospacedSystemFont(ofSize: 10, weight: .bold)
    private static let spacing: CGFloat = 12
    public static let height: CGFloat = 16

    private let parts: [Part]
    private let minimumWidth: CGFloat
    /// Changes exactly when the strip would look different.
    public let key: String
    /// What VoiceOver reads.
    public let spoken: String
    public var isEmpty: Bool { parts.isEmpty }
    public var width: CGFloat { max(parts.map(\.width).reduce(0, +) + Self.spacing * CGFloat(max(parts.count - 1, 0)), minimumWidth) }

    /// `reserving` lists gauges whose width the strip must be able to hold, so a rotating item never changes size.
    public init(_ gauges: [Gauge], reserving: [Gauge] = [], snapshot: Snapshot?, history: History, prefs: Prefs, color: NSColor = .black) {
        func part(_ gauge: Gauge, _ value: String) -> Part {
            let padded = String(repeating: " ", count: max(Self.widest(gauge, prefs) - value.count, 0)) + value
            return Part(label: NSAttributedString(string: gauge.label, attributes: [.font: Self.labelFont, .foregroundColor: color]),
                        value: NSAttributedString(string: padded, attributes: [.font: Self.font, .foregroundColor: color]),
                        bars: prefs.sparkline ? Self.bars(gauge, history, prefs) : [])
        }
        let values = gauges.map { Self.value($0, snapshot, prefs) }
        parts = zip(gauges, values).map(part)
        minimumWidth = reserving.map { part($0, "").width }.max() ?? 0
        key = parts.map(\.key).joined(separator: "|") + "/\(minimumWidth)"
        spoken = zip(gauges, values).map { "\($0.name) \($1)" }.joined(separator: ", ")
        self.color = color
    }
    private let color: NSColor

    /// Draws at the origin of the current, unflipped graphics context.
    public func draw() {
        var x: CGFloat = 0
        for part in parts {
            let labelSize = part.label.size(), valueSize = part.value.size()
            part.label.draw(at: NSPoint(x: x, y: ((Self.height - labelSize.height) / 2).rounded()))
            x += ceil(labelSize.width) + Part.space
            color.setFill()
            for (i, h) in part.bars.enumerated() {
                guard let h else { continue }
                NSRect(x: x + CGFloat(i) * (Part.bar + Part.gap), y: 3, width: Part.bar, height: h).fill()
            }
            x += part.graphWidth
            part.value.draw(at: NSPoint(x: x, y: ((Self.height - valueSize.height) / 2).rounded()))
            x += ceil(valueSize.width) + Self.spacing
        }
    }

    public var image: NSImage {
        let image = NSImage(size: NSSize(width: width, height: Self.height), flipped: false) { _ in draw(); return true }
        image.isTemplate = true
        return image
    }

    private static func widest(_ gauge: Gauge, _ prefs: Prefs) -> Int {
        switch gauge {
        case .cpu, .gpu: 4
        case .ram: prefs.memoryAmount == .percent ? 4 : 7
        case .disk: prefs.diskAmount == .percent ? 4 : 7
        case .net: 9
        case .power: 6
        }
    }

    private static func value(_ gauge: Gauge, _ snapshot: Snapshot?, _ prefs: Prefs) -> String {
        guard let s = snapshot else { return "-" }
        switch gauge {
        case .cpu: return s.cpu.map { Fmt.percent($0.total, places: 0) } ?? "-"
        case .gpu: return s.gpus.map(\.device).max().map { Fmt.percent($0, places: 0) } ?? "n/a"
        case .ram:
            guard let m = s.memory else { return "-" }
            switch prefs.memoryAmount { case .percent: return Fmt.percent(m.usedPercent, places: 0); case .used: return Fmt.memory(m.used); case .free: return Fmt.memory(m.available) }
        case .disk:
            guard let d = s.disk.boot else { return "-" }
            switch prefs.diskAmount { case .percent: return Fmt.percent(d.usedPercent, places: 0); case .used: return Fmt.bytes(d.used); case .free: return Fmt.bytes(d.available) }
        case .net:
            guard let i = s.network.inRate, let o = s.network.outRate else { return "-" }
            return Fmt.rate(i + o, bits: prefs.networkBits)
        case .power:
            return s.power.systemWatts.map { Fmt.watts($0) } ?? s.power.battery.map { Fmt.percent($0.percent, places: 0) } ?? "n/a"
        }
    }

    /// Bar heights in half points for the last dozen samples.
    private static func bars(_ gauge: Gauge, _ history: History, _ prefs: Prefs) -> [CGFloat?] {
        let count = 12, interval = prefs.sampleInterval
        func recent(_ m: Metric) -> [Double?] { history.buckets(m, columns: count, window: Double(count) * max(interval, 1), sampleInterval: interval) }
        func sum(_ a: Metric, _ b: Metric) -> [Double?] { zip(recent(a), recent(b)).map { x, y in x.map { $0 + (y ?? 0) } } }
        func scaled(_ values: [Double?], floor: Double) -> ([Double?], Double) { (values, Fmt.niceCeiling(values.compactMap { $0 }.max() ?? 0, floor: floor)) }
        let (values, top): ([Double?], Double) = switch gauge {
        case .cpu: (recent(.cpu), 100)
        case .gpu: (recent(.gpu), 100)
        case .ram: (recent(.memory), 100)
        case .disk: scaled(sum(.diskRead, .diskWrite), floor: 1_000_000)
        case .net: scaled(sum(.netIn, .netOut), floor: 10_000)
        case .power: scaled(recent(.watts), floor: 10)
        }
        return values.map { v in v.map { min(max(($0 / top * Double(Part.height) * 2).rounded() / 2, 0.5), Double(Part.height)) } }
    }
}
