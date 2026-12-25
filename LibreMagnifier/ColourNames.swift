import Foundation

/// Puts the nearest everyday name to a colour.
///
/// Measured in OKLab, where equal distances look about equally different,
/// against colours that people have been asked to name.
enum ColourNames {
    struct Name: Equatable {
        var base: String
        var shade: String?
    }

    private static let samples: [(Name, [UInt32])] = [
        (Name(base: "Black"), [0x000000, 0x141414, 0x1C1B1A, 0x15171C]),
        (Name(base: "Grey", shade: "Dark"), [0x363737, 0x4A4A4A, 0x59656D]),
        (Name(base: "Grey"), [0x808080, 0x929591, 0x7D7F7C, 0x8E8E93, 0xA6A6A6]),
        (Name(base: "Grey", shade: "Pale"), [0xB4B4B4, 0xC0C0C0, 0xD0D0D0, 0xD8DCD6]),
        (Name(base: "White"), [0xFFFFFF, 0xF2F2F2, 0xE8E8E8, 0xFFFFF4, 0xF4F0E8, 0xECF0F6]),
        (Name(base: "Red"), [0xE50000, 0xFF0000, 0xC81E1E, 0xFE2F4A, 0xD9544D]),
        (Name(base: "Red", shade: "Dark"), [0x840000, 0x650021, 0x980002, 0x4A0100]),
        (Name(base: "Pink"), [0xFF81C0, 0xFF69B4, 0xFF028D, 0xFF796C, 0xFF9AA2, 0xF4A0B4, 0xD58A94]),
        (Name(base: "Pink", shade: "Pale"), [0xFFD1DF, 0xFFC0CB, 0xFFD8D8]),
        (Name(base: "Pink", shade: "Dark"), [0xCB416B, 0xE0457B, 0xB5485D]),
        (Name(base: "Magenta"), [0xC20078, 0xFF00FF, 0xED0DD9, 0xCB00F5, 0xA00498]),
        (Name(base: "Orange"), [0xF97306, 0xFFA500, 0xFF7F50, 0xFE420F, 0xE17701]),
        (Name(base: "Orange", shade: "Pale"), [0xFFB07C, 0xFDAA48, 0xFFCFA0]),
        (Name(base: "Orange", shade: "Dark"), [0xC65102, 0xC04E01, 0xB7410E]),
        (Name(base: "Brown"), [0x653700, 0x7B4A2A, 0x8B5A2B, 0x7F5E46]),
        (Name(base: "Brown", shade: "Dark"), [0x341C02, 0x3B2A20, 0x4B2E14]),
        (Name(base: "Brown", shade: "Pale"), [0xAD8150, 0xB08D6E, 0xA9785A]),
        (Name(base: "Beige"), [0xE6DAA6, 0xF5F5DC, 0xD1B26F, 0xD2B48C, 0xE3CDB0, 0xC8AD8D, 0xF5DEB3]),
        (Name(base: "Yellow"), [0xFFFF14, 0xFFD700, 0xF7D51D, 0xFAC205, 0xE8C500]),
        (Name(base: "Yellow", shade: "Pale"), [0xFFFE7A, 0xFFFFB0, 0xFFF08A]),
        (Name(base: "Yellow", shade: "Dark"), [0xCEB301, 0xB59410, 0xA88905]),
        (Name(base: "Green"), [0x15B01A, 0x00A000, 0x01FF07, 0x3F9B0B, 0x5CA904, 0x4C9A5E, 0x89FE05, 0x6BA353]),
        (Name(base: "Green", shade: "Pale"), [0x96F97B, 0xC7FDB5, 0xAAFF32, 0x98FB98, 0xB5D8B0, 0x9DC183]),
        (Name(base: "Green", shade: "Dark"), [0x033500, 0x06470C, 0x6E750E, 0x677A04, 0x1F4D2B, 0x556B2F, 0x4B5D16]),
        (Name(base: "Turquoise"), [0x06C2AC, 0x13EAC9, 0x00FFFF, 0x40E0D0, 0x20A5A5]),
        (Name(base: "Turquoise", shade: "Dark"), [0x029386, 0x008080, 0x00555A]),
        (Name(base: "Turquoise", shade: "Pale"), [0xA8F0E4, 0xBFFFF5]),
        (Name(base: "Blue"), [0x0343DF, 0x0000FF, 0x1E70D0, 0x0504AA, 0x3B82F6, 0x5170D7, 0x4F738E]),
        (Name(base: "Blue", shade: "Pale"), [0x95D0FC, 0x75BBFD, 0xADD8E6, 0xC5DDF0, 0x8AB8D8]),
        (Name(base: "Blue", shade: "Dark"), [0x1F3B73, 0x00429D, 0x224C73]),
        (Name(base: "Navy"), [0x001146, 0x00035B, 0x000080, 0x01153E, 0x1B2440]),
        (Name(base: "Purple"), [0x7E1E9C, 0x9A0EEA, 0x800080, 0x8E5BC0, 0x6A3FA0, 0x6140EF]),
        (Name(base: "Purple", shade: "Pale"), [0xBF77F6, 0xC79FEF, 0xCEA2FD, 0x8E82FE, 0xDCC8F0]),
        (Name(base: "Purple", shade: "Dark"), [0x35063E, 0x380282, 0x4B0082, 0x3E2A4F]),
    ]

    private static let points: [(Name, SIMD3<Double>)] = samples.flatMap { name, all in
        all.map { (name, lab(Double($0 >> 16 & 255) / 255, Double($0 >> 8 & 255) / 255, Double($0 & 255) / 255)) }
    }

    /// - Parameters: sRGB, 0...1.
    static func nearest(r: Double, g: Double, b: Double) -> Name {
        let seen = lab(r, g, b)
        func distance(_ p: SIMD3<Double>) -> Double {
            let d = p - seen
            // Light and shade change how bright a thing is more than its hue.
            return d.x * d.x * 0.5 + d.y * d.y + d.z * d.z
        }
        return points.min { distance($0.1) < distance($1.1) }!.0
    }

    /// The usual colour of a patch of RGBA pixels, so that a speck or a letter
    /// does not count.
    static func usual(_ rgba: [UInt8]) -> (r: Double, g: Double, b: Double) {
        func middle(_ channel: Int) -> Double {
            let all = stride(from: channel, to: rgba.count, by: 4).map { rgba[$0] }.sorted()
            return Double(all[all.count / 2]) / 255
        }
        return (middle(0), middle(1), middle(2))
    }

    private static func lab(_ r: Double, _ g: Double, _ b: Double) -> SIMD3<Double> {
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        let (r, g, b) = (linear(r), linear(g), linear(b))
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return SIMD3(0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                     1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                     0.0259040371 * l + 0.0757717512 * m - 0.8086757660 * s)
    }
}
