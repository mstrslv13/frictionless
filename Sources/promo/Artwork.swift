import AppKit
import FrictionlessCore
import FrictionlessUI

/// An sRGB bitmap with no alpha channel, as App Store Connect requires. Origin is top left, one unit is one pixel.
@MainActor
struct Canvas {
    let context: CGContext
    let width: Int, height: Int
    private static let white = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1), black = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)

    init(_ width: Int, _ height: Int) {
        self.width = width; self.height = height
        context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        clear()
    }

    func clear() { fill(CGRect(x: 0, y: 0, width: width, height: height), white: false) }
    func fill(_ rect: CGRect, white: Bool = true) {
        context.setFillColor(white ? Self.white : Self.black)
        context.fill(rect)
    }
    func fill(_ rects: [CGRect]) { context.setFillColor(Self.white); context.fill(rects) }

    func headline(_ text: String, x: CGFloat, y: CGFloat, pitch: CGFloat) { PixelFont.draw(text, at: CGPoint(x: x, y: y), pitch: pitch, in: context) }

    func grid(_ grid: Grid, _ painter: GridPainter, x: CGFloat, y: CGFloat) {
        context.saveGState()
        context.translateBy(x: x, y: y)
        painter.draw(grid, rows: 0..<grid.height, in: context)
        context.restoreGState()
    }

    /// One line in the app's own typeface.
    func text(_ string: String, x: CGFloat, y: CGFloat, size: CGFloat, style: Style = []) {
        var line = Grid(width: string.count, height: 1)
        _ = line.put(0, 0, string, style)
        grid(line, GridPainter(pointSize: size, scale: 1), x: x, y: y)
    }

    /// The real menu bar drawing, enlarged.
    func strip(_ strip: GaugeStrip, x: CGFloat, y: CGFloat, scale: CGFloat) {
        context.saveGState()
        context.translateBy(x: x, y: y + GaugeStrip.height * scale)
        context.scaleBy(x: scale, y: -scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        strip.draw()
        NSGraphicsContext.restoreGraphicsState()
        context.restoreGState()
    }

    func write(_ path: String) {
        let url = URL(fileURLWithPath: path)
        try! FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try! NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!.write(to: url)
    }

    /// Raw pixels for ffmpeg.
    func emit() { FileHandle.standardOutput.write(Data(bytesNoCopy: context.data!, count: width * height * 4, deallocator: .none)) }
}

/// The poster graphics: a dot-matrix waveform that loops without a seam.
@MainActor
enum Poster {
    /// Sums of whole-number harmonics repeat exactly after one turn. Returns 0...1.
    static func wave(_ turn: Double, _ seed: Double = 0) -> Double {
        let a = turn * 2 * .pi
        let v = 0.5 + 0.24 * sin(a * 3 + seed) + 0.17 * sin(a * 7 + seed * 2.3) + 0.11 * sin(a * 13 + seed * 0.7) + 0.08 * sin(a * 29 + seed * 3.1)
        return min(max(v, 0), 1)
    }

    /// Header and universal art: the name between two rows of moving bars.
    static func name(_ c: Canvas, safe: CGRect, phase: Double) {
        c.clear()
        let pitch = (safe.width / CGFloat(PixelFont.width("FRICTIONLESS"))).rounded(.down)
        let nameWidth = CGFloat(PixelFont.width("FRICTIONLESS")) * pitch
        let center = safe.midY
        c.headline("FRICTIONLESS", x: safe.midX - nameWidth / 2, y: center - 3.5 * pitch, pitch: pitch)
        let step = pitch * 2, dot = (step * 0.72).rounded()
        let columns = Int((CGFloat(c.width) / step).rounded(.up)) + 1
        let left = safe.midX - CGFloat(columns) / 2 * step
        var dots: [CGRect] = []
        for i in 0..<columns {
            let x = left + CGFloat(i) * step
            // Bars stay clear of the name and grow towards the edges of the picture.
            let edge = Double(abs(x + dot / 2 - safe.midX) / (CGFloat(c.width) / 2))
            for (sign, seed) in [(CGFloat(-1), 0.0), (1, 1.9)] {
                let room = center - 3.5 * pitch - step * 1.5
                let h = wave(Double(i) / 160 - phase, seed) * (0.30 + 0.70 * edge * edge)
                let count = max(Int((h * Double(room / step)).rounded()), 1)
                for r in 0..<count {
                    let y = sign < 0 ? CGFloat(r) * step + (step - dot) / 2 : CGFloat(c.height) - CGFloat(r + 1) * step + (step - dot) / 2
                    dots.append(CGRect(x: x, y: y, width: dot, height: dot))
                }
            }
        }
        c.fill(dots)
    }

    /// Search art: four live readings big enough to read at thumbnail size.
    static func readings(_ c: Canvas, safe: CGRect, phase: Double) {
        c.clear()
        let rows: [(String, Double, Double)] = [("CPU", 0.4, 0.95), ("GPU", 2.2, 0.8), ("MEM", 4.1, 0.25), ("NET", 5.3, 0.9)]
        let pitch: CGFloat = 20, glyph = pitch * 7, high = 10, row = pitch * CGFloat(high)
        let gap = (safe.height - row * CGFloat(rows.count)) / CGFloat(rows.count - 1)
        let graphLeft = safe.minX + CGFloat(PixelFont.width("CPU ")) * pitch, graphRight = safe.maxX - CGFloat(PixelFont.width(" 100%")) * pitch
        // The frame bleeds out of the safe area, like a terminal window.
        let line: CGFloat = 8, inset: CGFloat = 330
        let box = CGRect(x: inset, y: inset, width: CGFloat(c.width) - inset * 2, height: CGFloat(c.height) - inset * 2)
        c.fill(box); c.fill(box.insetBy(dx: line, dy: line), white: false)
        let title = "FRICTIONLESS", titlePitch: CGFloat = 16
        let titleWidth = CGFloat(PixelFont.width(title)) * titlePitch
        c.fill(CGRect(x: safe.midX - titleWidth / 2 - 48, y: box.minY - 10, width: titleWidth + 96, height: 30), white: false)
        c.headline(title, x: safe.midX - titleWidth / 2, y: box.minY - 3.5 * titlePitch + line / 2, pitch: titlePitch)
        for (i, (label, seed, swing)) in rows.enumerated() {
            let y = safe.minY + CGFloat(i) * (row + gap) + row - glyph
            func level(_ turn: Double) -> Double { min(max(0.55 + (wave(turn, seed) - 0.5) * 1.5 * swing, 0.04), 1) }
            c.headline(label, x: safe.minX, y: y, pitch: pitch)
            let dot = (pitch * 0.72).rounded(), columns = Int((graphRight - graphLeft) / pitch)
            var dots: [CGRect] = []
            for x in 0..<columns {
                let turn = phase - Double(columns - 1 - x) / 240
                for r in 0..<max(Int((level(turn) * Double(high)).rounded()), 1) {
                    dots.append(CGRect(x: graphLeft + CGFloat(x) * pitch, y: y + glyph - CGFloat(r + 1) * pitch + (pitch - dot), width: dot, height: dot))
                }
            }
            c.fill(dots)
            // Numbers change twice a second, as they do in the app.
            let number = "\(Int((level((phase * 24).rounded(.down) / 24) * 100).rounded()))%"
            c.headline(number, x: safe.maxX - CGFloat(PixelFont.width(number)) * pitch, y: y, pitch: pitch)
        }
    }
}
