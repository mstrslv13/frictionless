import Foundation

public struct Style: OptionSet, Sendable, Hashable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let bold = Style(rawValue: 1)
    public static let reverse = Style(rawValue: 2)
}

public struct Cell: Sendable, Equatable {
    public var scalar: Unicode.Scalar = " "
    public var style: Style = []
}

public struct Rect: Sendable, Equatable {
    public var x: Int, y: Int, w: Int, h: Int
    public init(_ x: Int, _ y: Int, _ w: Int, _ h: Int) { self.x = x; self.y = y; self.w = max(w, 0); self.h = max(h, 0) }
    public func contains(x px: Int, y py: Int) -> Bool { px >= x && px < x + w && py >= y && py < y + h }
    public func inset(_ dx: Int, _ dy: Int) -> Rect { Rect(x + dx, y + dy, max(w - 2 * dx, 0), max(h - 2 * dy, 0)) }
}

/// A terminal screen: fixed cells, one scalar each. Writes outside the grid are ignored,
/// so no layout can crash the app however small the window gets.
public struct Grid: Sendable, Equatable {
    public let width: Int, height: Int
    public private(set) var cells: [Cell]

    public init(width: Int, height: Int) {
        self.width = max(width, 1); self.height = max(height, 1)
        cells = Array(repeating: Cell(), count: self.width * self.height)
    }

    public subscript(x: Int, y: Int) -> Cell {
        get { x >= 0 && x < width && y >= 0 && y < height ? cells[y * width + x] : Cell() }
        set { if x >= 0 && x < width && y >= 0 && y < height { cells[y * width + x] = newValue } }
    }

    public func row(_ y: Int) -> ArraySlice<Cell> { cells[(y * width)..<((y + 1) * width)] }

    /// Writes text, cut to `maxWidth` with an ellipsis. Returns the column after the last cell written.
    @discardableResult
    public mutating func put(_ x: Int, _ y: Int, _ text: String, _ style: Style = [], maxWidth: Int = .max) -> Int {
        let glyphs = Self.printable(text)
        let limit = max(min(maxWidth, width - x), 0)
        guard limit > 0 else { return x }
        let cut = glyphs.reduce(0) { $0 + $1.width } > limit
        var column = 0
        for glyph in glyphs {
            if cut, column + glyph.width > limit - 1 { self[x + column, y] = Cell(scalar: "…", style: style); column += 1; break }
            self[x + column, y] = Cell(scalar: glyph.scalar, style: style)
            // A wide character owns the next cell too.
            if glyph.width == 2 { self[x + column + 1, y] = Cell(scalar: " ", style: style) }
            column += glyph.width
        }
        return x + column
    }

    /// Volume and network names can hold anything. Composes accents into single characters,
    /// drops invisible ones, and marks the East Asian and emoji characters that need two cells.
    static func printable(_ text: String) -> [(scalar: Unicode.Scalar, width: Int)] {
        if text.utf8.allSatisfy({ $0 >= 32 && $0 < 127 }) { return text.unicodeScalars.map { ($0, 1) } }
        return text.precomposedStringWithCanonicalMapping.unicodeScalars.compactMap { scalar in
            switch scalar.properties.generalCategory {
            case .control, .format, .surrogate, .lineSeparator, .paragraphSeparator, .nonspacingMark, .enclosingMark: return nil
            default: break
            }
            switch scalar.value {
            case 0x1100...0x115F, 0x2E80...0x303E, 0x3041...0xA4CF, 0xAC00...0xD7A3, 0xF900...0xFAFF, 0xFE30...0xFE6F,
                 0xFF00...0xFF60, 0xFFE0...0xFFE6, 0x1F300...0x1FAFF, 0x20000...0x3FFFD: return (scalar, 2)
            default: return (scalar, 1)
            }
        }
    }

    public mutating func putRight(_ right: Int, _ y: Int, _ text: String, _ style: Style = []) {
        put(right - Self.printable(text).reduce(0) { $0 + $1.width }, y, text, style)
    }

    public mutating func restyle(_ r: Rect, _ style: Style) {
        for y in r.y..<(r.y + r.h) { for x in r.x..<(r.x + r.w) { self[x, y].style = style } }
    }

    // MARK: Lines. Each cell remembers which sides it connects to, so crossing lines join by themselves.

    private static let left: UInt8 = 1, right: UInt8 = 2, up: UInt8 = 4, down: UInt8 = 8
    private static let joints: [UInt8: Unicode.Scalar] = [
        3: "─", 12: "│", 10: "┌", 9: "┐", 6: "└", 5: "┘", 14: "├", 13: "┤", 11: "┬", 7: "┴", 15: "┼",
        1: "─", 2: "─", 4: "│", 8: "│",
    ]
    private static let sides: [Unicode.Scalar: UInt8] = [
        "─": 3, "│": 12, "┌": 10, "┐": 9, "└": 6, "┘": 5, "├": 14, "┤": 13, "┬": 11, "┴": 7, "┼": 15,
    ]

    /// Which of (left, right, up, down) a line character touches. The view uses this to draw seamless borders.
    public static func connections(of scalar: Unicode.Scalar) -> (left: Bool, right: Bool, up: Bool, down: Bool)? {
        guard let s = sides[scalar] else { return nil }
        return (s & left != 0, s & right != 0, s & up != 0, s & down != 0)
    }

    private mutating func join(_ x: Int, _ y: Int, _ mask: UInt8) {
        let merged = (Self.sides[self[x, y].scalar] ?? 0) | mask
        if let scalar = Self.joints[merged] { self[x, y] = Cell(scalar: scalar) }
    }

    public mutating func hline(_ x: Int, _ y: Int, _ length: Int) {
        guard length > 0 else { return }
        for i in 0..<length { join(x + i, y, (i > 0 ? Self.left : 0) | (i < length - 1 ? Self.right : 0)) }
    }

    public mutating func vline(_ x: Int, _ y: Int, _ length: Int) {
        guard length > 0 else { return }
        for i in 0..<length { join(x, y + i, (i > 0 ? Self.up : 0) | (i < length - 1 ? Self.down : 0)) }
    }

    public mutating func box(_ r: Rect) {
        guard r.w > 1, r.h > 1 else { return }
        let x1 = r.x + r.w - 1, y1 = r.y + r.h - 1
        join(r.x, r.y, Self.right | Self.down); join(x1, r.y, Self.left | Self.down)
        join(r.x, y1, Self.right | Self.up); join(x1, y1, Self.left | Self.up)
        for x in (r.x + 1)..<max(x1, r.x + 1) { join(x, r.y, Self.left | Self.right); join(x, y1, Self.left | Self.right) }
        for y in (r.y + 1)..<max(y1, r.y + 1) { join(r.x, y, Self.up | Self.down); join(x1, y, Self.up | Self.down) }
    }

    /// The screen as plain text, ready to paste into a ticket or a chat.
    public var text: String {
        (0..<height).map { y in
            var line = String(String.UnicodeScalarView(row(y).map(\.scalar)))
            while line.last == " " { line.removeLast() }
            return line
        }.joined(separator: "\n")
    }
}
