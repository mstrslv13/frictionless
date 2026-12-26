import CoreGraphics

/// A 5x7 dot-matrix alphabet drawn for this project, so headlines match the graphs and the icon.
enum PixelFont {
    private static let glyphs: [Character: [UInt8]] = [
        "A": [14, 17, 17, 31, 17, 17, 17], "B": [30, 17, 17, 30, 17, 17, 30], "C": [14, 17, 16, 16, 16, 17, 14],
        "D": [30, 17, 17, 17, 17, 17, 30], "E": [31, 16, 16, 30, 16, 16, 31], "F": [31, 16, 16, 30, 16, 16, 16],
        "G": [14, 17, 16, 23, 17, 17, 14], "H": [17, 17, 17, 31, 17, 17, 17], "I": [14, 4, 4, 4, 4, 4, 14],
        "J": [7, 2, 2, 2, 2, 18, 12], "K": [17, 18, 20, 24, 20, 18, 17], "L": [16, 16, 16, 16, 16, 16, 31],
        "M": [17, 27, 21, 21, 17, 17, 17], "N": [17, 25, 21, 19, 17, 17, 17], "O": [14, 17, 17, 17, 17, 17, 14],
        "P": [30, 17, 17, 30, 16, 16, 16], "Q": [14, 17, 17, 17, 21, 18, 13], "R": [30, 17, 17, 30, 20, 18, 17],
        "S": [15, 16, 16, 14, 1, 1, 30], "T": [31, 4, 4, 4, 4, 4, 4], "U": [17, 17, 17, 17, 17, 17, 14],
        "V": [17, 17, 17, 17, 17, 10, 4], "W": [17, 17, 17, 21, 21, 27, 17], "X": [17, 17, 10, 4, 10, 17, 17],
        "Y": [17, 17, 10, 4, 4, 4, 4], "Z": [31, 1, 2, 4, 8, 16, 31],
        "0": [14, 17, 19, 21, 25, 17, 14], "1": [4, 12, 4, 4, 4, 4, 14], "2": [14, 17, 1, 6, 8, 16, 31],
        "3": [30, 1, 1, 14, 1, 1, 30], "4": [2, 6, 10, 18, 31, 2, 2], "5": [31, 16, 30, 1, 1, 17, 14],
        "6": [14, 16, 16, 30, 17, 17, 14], "7": [31, 1, 2, 4, 8, 8, 8], "8": [14, 17, 17, 14, 17, 17, 14],
        "9": [14, 17, 17, 15, 1, 1, 14], "%": [24, 25, 2, 4, 8, 19, 3], ".": [0, 0, 0, 0, 0, 12, 12],
        ",": [0, 0, 0, 0, 12, 4, 8], " ": [0, 0, 0, 0, 0, 0, 0], "_": [31, 31, 31, 31, 31, 31, 31],
    ]
    static let height = 7

    /// Width in dots, counting one blank column between letters.
    static func width(_ text: String) -> Int { max(text.count * 6 - 1, 0) }

    static func draw(_ text: String, at origin: CGPoint, pitch: CGFloat, in context: CGContext) {
        let dot = max((pitch * 0.84).rounded(), 1)
        var rects: [CGRect] = []
        for (i, character) in text.enumerated() {
            guard let rows = glyphs[character] else { fatalError("no glyph for \(character)") }
            for (y, bits) in rows.enumerated() {
                for x in 0..<5 where bits & (16 >> UInt8(x)) != 0 {
                    rects.append(CGRect(x: origin.x + CGFloat(i * 6 + x) * pitch, y: origin.y + CGFloat(y) * pitch, width: dot, height: dot))
                }
            }
        }
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(rects)
    }
}
