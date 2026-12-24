import CoreGraphics
import Foundation

/// Puts the pieces of a table, bill or price list back into rows. Read as
/// ordinary print, all the names would come first and then all the prices.
enum TableRows {
    static func join(_ pieces: [TextLine]) -> String {
        let fromRight = isRightToLeft(pieces.map(\.text).joined(separator: " "))
        // Levels the page first: at a slant of a few degrees, a price is already
        // beside the wrong name. The longest pieces show the slant best.
        let long = pieces.sorted { $0.box.width > $1.box.width }.prefix(max(pieces.count / 2, 1)).map(\.slope).sorted()
        let slope = long.isEmpty ? 0 : long[long.count / 2]
        let level = pieces.map { piece in
            let b = piece.box, height = max(b.height - abs(slope) * b.width, b.height * 0.2)
            return TextLine(text: piece.text, box: CGRect(
                x: b.minX, y: b.midY - slope * b.midX - height / 2, width: b.width, height: height))
        }
        // From one side to the other, each piece beside its neighbour.
        var rows: [[TextLine]] = []
        for piece in level.sorted(by: { $0.box.minX < $1.box.minX }) {
            func fit(_ row: [TextLine]) -> CGFloat {
                guard let last = row.last, piece.box.minX > last.box.midX else { return 0 }
                return overlap(last.box, piece.box)
            }
            if let best = rows.indices.max(by: { fit(rows[$0]) < fit(rows[$1]) }), fit(rows[best]) > 0.4 {
                rows[best].append(piece)
            } else {
                rows.append([piece])
            }
        }
        return rows
            .sorted { $0[0].box.midY < $1[0].box.midY }
            .map { row in (fromRight ? row.reversed() : row).map(\.text).joined(separator: ", ") }
            .joined(separator: "\n")
    }

    /// How much of the lower of the two is beside the other, 0...1.
    private static func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let shared = min(a.maxY, b.maxY) - max(a.minY, b.minY)
        return max(shared, 0) / max(min(a.height, b.height), 0.0001)
    }

    private static func isRightToLeft(_ text: String) -> Bool {
        let letters = text.unicodeScalars.filter { $0.properties.isAlphabetic }
        let right = letters.filter { (0x0590...0x08FF).contains($0.value) || (0xFB1D...0xFEFC).contains($0.value) }
        return right.count * 2 > letters.count
    }
}
