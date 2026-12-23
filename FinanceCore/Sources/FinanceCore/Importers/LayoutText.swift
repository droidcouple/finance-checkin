import Foundation

/// Rebuilds the visual rows of a PDF page from character positions.
///
/// PDF text order often follows how the file was written, not how it looks: a table can come
/// out one column at a time, so an ISIN ends up far from its quantity and value. Grouping
/// characters by their baseline and sorting them left to right restores each printed row, with
/// a wide gap marking a new table cell (written as two spaces). The same idea is used by
/// casparser (MIT), which positions every cell before reading CAS tables.
///
/// Characters outside printable ASCII (other than ₹) are dropped. CDSL statements overlay
/// Hindi labels on the English ones, and those glyphs otherwise break up numbers and names.
public enum LayoutText {
    /// One character and its box in page coordinates (origin bottom-left, y grows upward, as in PDFKit).
    public struct Glyph: Sendable {
        public var character: Character
        public var minX: Double
        public var minY: Double
        public var width: Double
        public var height: Double

        public init(character: Character, minX: Double, minY: Double, width: Double, height: Double) {
            self.character = character
            self.minX = minX
            self.minY = minY
            self.width = width
            self.height = height
        }

        var maxX: Double { minX + width }
        var midY: Double { minY + height / 2 }
    }

    /// Text lines for one page, top to bottom. Cells are separated by two spaces.
    public static func lines(from glyphs: [Glyph]) -> [String] {
        let usable = glyphs.filter { g in
            guard g.width > 0, g.height > 0, g.width.isFinite, g.height.isFinite else { return false }
            if g.character == "₹" { return true }
            guard let a = g.character.asciiValue else { return false }
            return a > 32 && a < 127
        }
        guard !usable.isEmpty else { return [] }

        // Group into rows: a glyph joins a row when its vertical centre is within a fraction
        // of the row's typical height.
        let sorted = usable.sorted { $0.midY > $1.midY }
        var rows: [[Glyph]] = []
        var rowMid: [Double] = []
        var rowHeight: [Double] = []
        for g in sorted {
            if let last = rows.indices.last, abs(rowMid[last] - g.midY) <= max(1.5, min(rowHeight[last], g.height) * 0.45) {
                rows[last].append(g)
                let n = Double(rows[last].count)
                rowMid[last] += (g.midY - rowMid[last]) / n
                rowHeight[last] += (g.height - rowHeight[last]) / n
            } else {
                rows.append([g])
                rowMid.append(g.midY)
                rowHeight.append(g.height)
            }
        }

        return rows.map { row in
            let glyphs = row.sorted { $0.minX < $1.minX }
            let height = glyphs.map(\.height).sorted()[glyphs.count / 2]
            var text = ""
            var previous: Glyph?
            for g in glyphs {
                if let p = previous {
                    // Same character drawn twice at (almost) the same place: fake bold or an overlay.
                    if g.character == p.character && abs(g.minX - p.minX) < max(0.5, p.width * 0.3) { continue }
                    let gap = g.minX - p.maxX
                    if gap > height * 1.1 { text += "  " }
                    else if gap > height * 0.18 { text += " " }
                }
                text.append(g.character)
                previous = g
            }
            return text
        }
    }
}
