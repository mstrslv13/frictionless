import Foundation

public enum Link: String, Sendable, CaseIterable {
    case source = "https://github.com/mstrslv13/frictionless"
    case support = "https://github.com/mstrslv13/frictionless/issues"
}

public enum Action: Sendable, Equatable {
    case go(Page), adjust(SettingID, Int), move(Gauge, Int), selectRow(Int)
    case span(Int), pause, copyText, copyCSV, openWindow, close, quit, open(Link)
}

/// Something on screen that responds to a click, described well enough for VoiceOver to announce it.
public struct Region: Sendable, Equatable {
    public enum Role: Sendable, Equatable { case button, tab(selected: Bool), checkbox(on: Bool), value(String) }
    public var rect: Rect
    public var action: Action
    public var label: String
    public var role: Role
}

public struct Readout: Sendable, Equatable {
    public var rect: Rect
    public var text: String
}

public struct Frame: Sendable, Equatable {
    public var grid: Grid
    public var regions: [Region] = []
    public var readouts: [Readout] = []
    public init(width: Int, height: Int) { grid = Grid(width: width, height: height) }

    public func action(x: Int, y: Int) -> Action? { regions.last { $0.rect.contains(x: x, y: y) }?.action }
}

public enum Braille {
    // Dot bits by row (top to bottom) for the left and right half of a cell.
    private static let leftBits: [UInt32] = [0x01, 0x02, 0x04, 0x40]
    private static let rightBits: [UInt32] = [0x08, 0x10, 0x20, 0x80]

    /// Bars of dots, two samples per cell and four levels per row. A reading of zero still lights
    /// the bottom dot, which is how "idle" differs from "no data".
    public static func area(_ values: [Double?], width: Int, height: Int, scale: Double, inverted: Bool = false) -> [[Unicode.Scalar]] {
        guard width > 0, height > 0 else { return [] }
        let levels = height * 4
        let heights: [Int] = values.map { v in
            guard let v, v.isFinite, scale > 0 else { return 0 }
            return Int(min(max((v / scale * Double(levels)).rounded(), 1), Double(levels)))
        }
        return (0..<height).map { row in
            (0..<width).map { column in
                var bits: UInt32 = 0
                for dot in 0..<4 {
                    let level = inverted ? row * 4 + dot : levels - 1 - (row * 4 + dot)
                    if column * 2 < heights.count, heights[column * 2] > level { bits |= leftBits[dot] }
                    if column * 2 + 1 < heights.count, heights[column * 2 + 1] > level { bits |= rightBits[dot] }
                }
                return bits == 0 ? " " : Unicode.Scalar(0x2800 + bits)!
            }
        }
    }
}

extension Frame {
    mutating func area(_ r: Rect, _ values: [Double?], scale: Double) {
        for (dy, line) in Braille.area(values, width: r.w, height: r.h, scale: scale).enumerated() {
            for (dx, scalar) in line.enumerated() where scalar != " " { grid[r.x + dx, r.y + dy] = Cell(scalar: scalar) }
        }
    }

    /// A box whose title and headline value sit in its top border.
    mutating func panel(_ r: Rect, title: String, value: String = "", action: Action? = nil, hint: String = "") {
        grid.box(r)
        grid.put(r.x + 2, r.y, " \(title) ", .bold, maxWidth: r.w - 4)
        if !value.isEmpty { grid.putRight(r.x + r.w - 2, r.y, " \(value) ", .bold) }
        if let action { regions.append(Region(rect: r, action: action, label: hint, role: .button)) }
    }

    /// `[||||||      42%]`
    mutating func meter(_ x: Int, _ y: Int, _ width: Int, percent: Double?, text: String) {
        guard width > 2 else { return }
        grid.put(x, y, "[", .bold); grid.put(x + width - 1, y, "]", .bold)
        let inner = width - 2
        if let percent, percent.isFinite {
            let filled = Int(min(max((percent / 100 * Double(inner)).rounded(), percent > 0.05 ? 1 : 0), Double(inner)))
            for i in 0..<filled { grid[x + 1 + i, y] = Cell(scalar: "|") }
        }
        let label = String(text.suffix(inner))
        let start = x + width - 1 - label.count
        grid.put(start, y, label)
    }

    mutating func pair(_ x: Int, _ y: Int, _ width: Int, _ key: String, _ value: String) {
        let valueWidth = value.unicodeScalars.count
        grid.put(x, y, key, maxWidth: max(width - valueWidth - 1, 0))
        grid.putRight(x + width, y, value, .bold)
    }

    /// Key/value pairs laid out in columns, top to bottom then left to right.
    mutating func table(_ r: Rect, columns: Int, _ pairs: [(String, String)]) {
        guard r.h > 0, columns > 0, !pairs.isEmpty else { return }
        let gap = 3
        let columnWidth = (r.w - gap * (columns - 1)) / columns
        let rows = min((pairs.count + columns - 1) / columns, r.h)
        for (i, item) in pairs.enumerated() {
            let column = i / rows, row = i % rows
            guard column < columns else { break }
            let x = r.x + column * (columnWidth + gap)
            // The last column absorbs the rounding, so values always end flush with the border.
            pair(x, r.y + row, column == columns - 1 ? r.x + r.w - x : columnWidth, item.0, item.1)
        }
    }

    mutating func say(_ r: Rect, _ text: String) { readouts.append(Readout(rect: r, text: text)) }
}
