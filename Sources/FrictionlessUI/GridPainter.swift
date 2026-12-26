import AppKit
import CoreText
import FrictionlessCore

/// Paints a character grid in exactly two colours: white and black.
/// Letters come from the system monospaced font. Borders, blocks and graph dots are drawn
/// as shapes snapped to device pixels, so they join without seams at every size.
@MainActor
public final class GridPainter {
    public let cell: CGSize
    public let scale: CGFloat
    private let regular: CTFont, bold: CTFont
    private let baseline: CGFloat
    private var glyphs: [GlyphKey: (CTFont, CGGlyph)] = [:]
    private struct GlyphKey: Hashable { var scalar: Unicode.Scalar; var bold: Bool }

    private static let white = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
    private static let black = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)

    public init(pointSize: CGFloat, scale: CGFloat) {
        self.scale = max(scale, 1)
        regular = NSFont.monospacedSystemFont(ofSize: pointSize, weight: .regular) as CTFont
        bold = NSFont.monospacedSystemFont(ofSize: pointSize, weight: .bold) as CTFont
        var glyph = CGGlyph(0), character = UniChar(77), advance = CGSize.zero
        CTFontGetGlyphsForCharacters(regular, &character, &glyph, 1)
        CTFontGetAdvancesForGlyphs(regular, .horizontal, &glyph, &advance, 1)
        func snap(_ v: CGFloat) -> CGFloat { (v * max(scale, 1)).rounded() / max(scale, 1) }
        let ascent = CTFontGetAscent(regular), descent = CTFontGetDescent(regular)
        cell = CGSize(width: max(snap(advance.width), 1), height: max(snap((ascent + descent) * 1.08), 1))
        baseline = snap((cell.height - ascent - descent) / 2 + ascent)
    }

    public func size(columns: Int, rows: Int) -> CGSize {
        CGSize(width: cell.width * CGFloat(columns), height: cell.height * CGFloat(rows))
    }

    public func rect(_ r: Rect) -> CGRect {
        CGRect(x: CGFloat(r.x) * cell.width, y: CGFloat(r.y) * cell.height, width: CGFloat(r.w) * cell.width, height: CGFloat(r.h) * cell.height)
    }

    /// Shapes and glyphs are gathered first and painted in a few large calls,
    /// which costs a fraction of painting cell by cell.
    private struct Batch {
        var rects: [CGRect] = []
        var glyphs: [ObjectIdentifier: (font: CTFont, glyphs: [CGGlyph], positions: [CGPoint])] = [:]
    }

    /// Draws into a context whose origin is the top left corner with y growing downwards.
    public func draw(_ grid: Grid, rows: Range<Int>, in context: CGContext) {
        let visible = rows.clamped(to: 0..<grid.height)
        guard !visible.isEmpty else { return }
        var backgrounds: [CGRect] = [], normal = Batch(), reversed = Batch()
        for y in visible {
            for (x, c) in grid.row(y).enumerated() {
                let box = CGRect(x: CGFloat(x) * cell.width, y: CGFloat(y) * cell.height, width: cell.width, height: cell.height)
                let isReversed = c.style.contains(.reverse)
                if isReversed { backgrounds.append(box) }
                guard c.scalar != " " else { continue }
                if isReversed { add(c, box, to: &reversed) } else { add(c, box, to: &normal) }
            }
        }
        context.setFillColor(Self.black)
        context.fill(rect(Rect(0, visible.lowerBound, grid.width, visible.count)))
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.setFillColor(Self.white)
        context.fill(backgrounds)
        paint(normal, in: context)
        context.setFillColor(Self.black)
        paint(reversed, in: context)
    }

    private func add(_ c: Cell, _ box: CGRect, to batch: inout Batch) {
        switch c.scalar.value {
        case 0x2500...0x257F: line(c.scalar, box, &batch.rects)
        case 0x2588, 0x2591...0x2593: shade(c.scalar, box, &batch.rects)
        case 0x2800...0x28FF: braille(c.scalar.value - 0x2800, box, &batch.rects)
        default:
            guard let (font, glyph) = resolve(c.scalar, bold: c.style.contains(.bold)) else { return }
            // The text matrix flips y, so positions are given in flipped space.
            let position = CGPoint(x: box.minX, y: -(box.minY + baseline))
            batch.glyphs[ObjectIdentifier(font), default: (font, [], [])].glyphs.append(glyph)
            batch.glyphs[ObjectIdentifier(font)]!.positions.append(position)
        }
    }

    private func paint(_ batch: Batch, in context: CGContext) {
        context.fill(batch.rects)
        for run in batch.glyphs.values { CTFontDrawGlyphs(run.font, run.glyphs, run.positions, run.glyphs.count, context) }
    }

    private func snap(_ v: CGFloat) -> CGFloat { (v * scale).rounded() / scale }

    private func line(_ scalar: Unicode.Scalar, _ box: CGRect, _ out: inout [CGRect]) {
        guard let c = Grid.connections(of: scalar) else { return }
        let weight = max(1, snap(cell.height / 16))
        let x = snap(box.midX - weight / 2), y = snap(box.midY - weight / 2)
        if c.left { out.append(CGRect(x: box.minX, y: y, width: x + weight - box.minX, height: weight)) }
        if c.right { out.append(CGRect(x: x, y: y, width: box.maxX - x, height: weight)) }
        if c.up { out.append(CGRect(x: x, y: box.minY, width: weight, height: y + weight - box.minY)) }
        if c.down { out.append(CGRect(x: x, y: y, width: weight, height: box.maxY - y)) }
    }

    /// Shades are patterns of white dots, not greys.
    private func shade(_ scalar: Unicode.Scalar, _ box: CGRect, _ out: inout [CGRect]) {
        if scalar == "█" { out.append(box); return }
        let p = max(1, snap(cell.height / 16)), step = p * (scalar == "░" ? 4 : 2)
        var dots: [CGRect] = []
        // Anchored to the whole grid so the pattern runs unbroken from cell to cell.
        // Start with dots that begin in the previous cell, or their overlap would leave a seam.
        var row = (box.minY / p).rounded(.down)
        while row * p < box.maxY {
            let line = Int(row)
            if scalar == "▓" {
                let y = row * p
                if line % 2 == 0 { dots.append(CGRect(x: box.minX, y: y, width: box.width, height: p)) } else { addDots(line: line, offset: 0) }
            } else if scalar == "▒" { addDots(line: line, offset: CGFloat(line % 2) * p) }
            else if line % 2 == 0 { addDots(line: line, offset: CGFloat(line / 2 % 2) * 2 * p) }
            row += 1
        }
        func addDots(line: Int, offset: CGFloat) {
            var x = ((box.minX - offset) / step).rounded(.down) * step + offset
            while x < box.maxX { dots.append(CGRect(x: x, y: CGFloat(line) * p, width: p, height: p)); x += step }
        }
        out += dots.map { $0.intersection(box) }.filter { !$0.isEmpty }
    }

    private static let dots: [(UInt32, CGFloat, CGFloat)] = [(0x01, 0, 0), (0x02, 0, 1), (0x04, 0, 2), (0x40, 0, 3), (0x08, 1, 0), (0x10, 1, 1), (0x20, 1, 2), (0x80, 1, 3)]

    private func braille(_ bits: UInt32, _ box: CGRect, _ out: inout [CGRect]) {
        let w = box.width / 2, h = box.height / 4
        let dot = max(1, snap(min(w, h) * 0.62))
        for (bit, column, row) in Self.dots where bits & bit != 0 {
            out.append(CGRect(x: snap(box.minX + w * column + (w - dot) / 2), y: snap(box.minY + h * row + (h - dot) / 2), width: dot, height: dot))
        }
    }

    private func resolve(_ scalar: Unicode.Scalar, bold isBold: Bool) -> (CTFont, CGGlyph)? {
        let key = GlyphKey(scalar: scalar, bold: isBold)
        if let hit = glyphs[key] { return hit }
        let base = isBold ? bold : regular
        var units = Array(String(scalar).utf16), found = [CGGlyph](repeating: 0, count: units.count)
        var font = base
        if !CTFontGetGlyphsForCharacters(base, &units, &found, units.count) {
            let text = String(scalar) as CFString
            font = CTFontCreateForString(base, text, CFRange(location: 0, length: CFStringGetLength(text)))
            guard CTFontGetGlyphsForCharacters(font, &units, &found, units.count) else { return nil }
            // Emoji fonts carry their own colours. This app has none, so show a plain marker instead.
            if CTFontGetSymbolicTraits(font).contains(.traitColorGlyphs) { return scalar == "◆" ? nil : resolve("◆", bold: isBold) }
        }
        glyphs[key] = (font, found[0])
        return (font, found[0])
    }
}
