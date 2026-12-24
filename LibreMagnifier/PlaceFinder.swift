import CoreImage
import SwiftUI

/// The line someone stopped at, and the lines round it, so that the same line
/// can be found again and not a similar one elsewhere.
struct SavedPlace: Codable, Equatable {
    var before: String
    var line: String
    var after: String

    /// How well the lines at `i` match, 0...1.
    func likeness(to lines: [String], at i: Int) -> Double {
        let middle = Self.likeness(line, lines[i])
        guard middle > 0.55 else { return 0 }
        // A neighbour may be cut off by the edge of the picture. Then it does
        // not count, unless the line is too short to be sure of alone.
        var sum = middle * 2, weight = 2.0
        for (mine, j) in [(before, i - 1), (after, i + 1)] where mine.count >= 4 {
            if lines.indices.contains(j) {
                sum += Self.likeness(mine, lines[j]); weight += 1
            } else if line.count < 12 {
                weight += 1
            }
        }
        return sum / weight
    }

    /// Letters and numbers only: spacing and punctuation are often misread.
    static func plain(_ text: String) -> String {
        String(text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .unicodeScalars.filter { $0.properties.isAlphabetic || $0.properties.numericType != nil }.map(Character.init))
    }

    /// Shared pairs of neighbouring letters, which a few misread ones only
    /// slightly reduce.
    static func likeness(_ a: String, _ b: String) -> Double {
        let a = Array(a), b = Array(b)
        guard a.count > 1, b.count > 1 else { return a == b && !a.isEmpty ? 1 : 0 }
        var pairs: [[Character]: Int] = [:]
        for i in 1..<a.count { pairs[[a[i - 1], a[i]], default: 0] += 1 }
        var shared = 0
        for i in 1..<b.count {
            let pair = [b[i - 1], b[i]]
            if let n = pairs[pair], n > 0 { pairs[pair] = n - 1; shared += 1 }
        }
        return Double(2 * shared) / Double(a.count + b.count - 2)
    }

    static func make(from lines: [String], at i: Int) -> SavedPlace {
        SavedPlace(before: i > 0 ? lines[i - 1] : "", line: lines[i],
                   after: i + 1 < lines.count ? lines[i + 1] : "")
    }

    /// The line that best matches any of the places, if one is good enough.
    static func find(_ places: [SavedPlace], in lines: [String]) -> (line: Int, place: Int)? {
        var best = (score: 0.65, line: -1, place: -1)
        for (p, place) in places.enumerated() {
            for i in lines.indices {
                let score = place.likeness(to: lines, at: i)
                if score > best.score { best = (score, i, p) }
            }
        }
        return best.line < 0 ? nil : (best.line, best.place)
    }
}

/// Remembers where reading stopped, and finds it again on the page.
@MainActor
final class PlaceFinder: ObservableObject {
    /// The place, as a 0...1 rectangle from the picture's top left.
    @Published private(set) var match: CGRect?
    @Published private(set) var places: [SavedPlace] = []

    private var lines: [TextLine] = []
    private let key = "savedPlaces"
    /// Enough for several books at once.
    private let limit = 20

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([SavedPlace].self, from: data) { places = saved }
    }

    /// One pass. Returns true when the place has just come into view.
    func search(_ image: CIImage) async -> Bool {
        let found = await TextLine.read(image)
        guard !Task.isCancelled else { return false }
        lines = found
        let before = match
        match = SavedPlace.find(places, in: found.map { SavedPlace.plain($0.text) }).map { found[$0.line].box }
        return before == nil && match != nil
    }

    /// Saves the line under a tap. False when there is no line there.
    func save(at point: CGPoint) -> Bool {
        func distance(_ box: CGRect) -> CGFloat {
            hypot(max(box.minX - point.x, 0, point.x - box.maxX), max(box.minY - point.y, 0, point.y - box.maxY))
        }
        guard let i = lines.indices.min(by: { distance(lines[$0].box) < distance(lines[$1].box) }),
              distance(lines[i].box) < 0.04 else { return false }
        let text = lines.map { SavedPlace.plain($0.text) }
        guard text[i].count >= 3 else { return false }
        // One place to a page: the old one here is replaced.
        while let old = SavedPlace.find(places, in: text) { places.remove(at: old.place) }
        places.insert(.make(from: text, at: i), at: 0)
        places = Array(places.prefix(limit))
        match = lines[i].box
        store()
        return true
    }

    func stop() { match = nil; lines = [] }

    func forgetAll() {
        places = []
        stop()
        store()
    }

    private func store() {
        UserDefaults.standard.set(try? JSONEncoder().encode(places), forKey: key)
    }
}
