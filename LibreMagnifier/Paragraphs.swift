import CoreGraphics
import Foundation

/// Turns lines of print back into paragraphs, so that a sentence is neither
/// read with a pause at the end of every line nor wrapped twice on screen.
///
/// Lists, addresses, menus and poems keep their lines. The test is the one a
/// typesetter applies: if the next word would have fitted on the line, the
/// line was ended on purpose.
enum Paragraphs {

    /// - Parameters:
    ///   - aspect: width of the picture divided by its height.
    ///   - isWord: whether something is a word, to tell a word split by a
    ///     hyphen from one that is spelt with a hyphen.
    static func join(_ lines: [TextLine], aspect: CGFloat, isWord: (String) -> Bool = { _ in true }) -> String {
        let lines = lines.compactMap { line -> TextLine? in
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            // Widths in the same unit as heights.
            let b = line.box
            return TextLine(text: text, box: CGRect(x: b.minX * aspect, y: b.minY, width: b.width * aspect, height: b.height))
        }

        // Widely spaced print has wide gaps everywhere, so a gap only parts
        // two paragraphs when it is wide for this page.
        let heights = lines.map(\.box.height).sorted()
        let typical = heights.isEmpty ? 0 : heights[heights.count / 2]
        // From middle to middle, in line heights. A line without tall letters
        // measures small, so the height is evened out towards the usual one.
        func step(_ a: TextLine, _ b: TextLine) -> CGFloat {
            let height = max(a.box.height, b.box.height)
            return (b.box.midY - a.box.midY) / max(height, min(typical, height * 1.4))
        }
        let steps = zip(lines, lines.dropFirst()).map(step).filter { $0 > 0.5 && $0 < 3.5 }.sorted()
        let usual = steps.isEmpty ? 1 : steps[steps.count / 2]
        let widest = max(1.9, usual * 1.25)

        var blocks: [[TextLine]] = []
        for line in lines {
            if let last = blocks.last?.last, step(last, line) > 0.5, step(last, line) < widest, follows(line, last) {
                blocks[blocks.count - 1].append(line)
            } else {
                blocks.append([line])
            }
        }
        return blocks.map { joinBlock($0, isWord: isWord) }.joined(separator: "\n\n")
    }

    /// Whether a line sits directly under another, in the same size of print.
    private static func follows(_ next: TextLine, _ line: TextLine) -> Bool {
        let a = line.box, b = next.box
        // A short word such as "own" has no tall letters, so measures small.
        let alike = min(line.text.count, next.text.count) < 8 ? 0.4 : 0.6
        let height = max(a.height, b.height)
        let shared = min(a.maxX, b.maxX) - max(a.minX, b.minX)
        return min(a.height, b.height) / height > alike
            && shared > min(a.width, b.width) * 0.5
    }

    private static func joinBlock(_ lines: [TextLine], isWord: (String) -> Bool) -> String {
        let left = lines.map(\.box.minX).min()!, right = lines.map(\.box.maxX).max()!
        let pairs = Array(zip(lines, lines.dropFirst()))
        let ended = pairs.map { endedOnPurpose($0, before: $1, left: left, right: right) }

        // A list has short lines that do not end a sentence, and in a poem
        // every line has a capital. In either, a capital starts a new line
        // even where the line before happens to be a long one.
        let list = zip(pairs, ended).contains { pair, ended in
            ended && !startsItem(pair.1.text) && !endsSentence(pair.0.text)
        }
        let poem = lines.count > 2 && lines.allSatisfy { startsWithCapital($0.text) }

        var text = lines[0].text
        for ((_, b), ended) in zip(pairs, ended) {
            if ended || (list || poem) && (startsWithCapital(b.text) || b.text.first?.isNumber == true) {
                text += "\n" + b.text
            } else {
                append(b.text, to: &text, isWord: isWord)
            }
        }
        return text
    }

    private static func endsSentence(_ text: String) -> Bool {
        text.last { !"\"'”’»)".contains($0) }.map { ".!?:;。!?؟।".contains($0) } ?? false
    }

    /// A capital on the first letter only: a notice all in capitals says
    /// nothing about where its lines begin.
    private static func startsWithCapital(_ text: String) -> Bool {
        let word = text.prefix { !$0.isWhitespace }.filter(\.isLetter)
        guard let first = word.first, first.isUppercase else { return false }
        return word.count == 1 || word.dropFirst().contains(where: \.isLowercase)
    }

    private static func endedOnPurpose(_ a: TextLine, before b: TextLine, left: CGFloat, right: CGFloat) -> Bool {
        if startsItem(b.text) { return true }
        let letter = a.box.width / CGFloat(max(a.text.count, 1))
        let before = a.box.minX - left, after = right - a.box.maxX
        let centred = before > letter && abs(before - after) < letter * 1.5
        let room = centred ? before + after : isRightToLeft(a.text) ? before : after
        let next = spaceless(b.text.first) ? 1 : b.text.prefix { !$0.isWhitespace }.count + 1
        // Print is not perfectly even, so a close call counts as full.
        return room > (CGFloat(next) + 1.5) * letter
    }

    /// A bullet, or a number such as "2." or "3)".
    private static func startsItem(_ text: String) -> Bool {
        text.range(of: #"^([•●▪◦‣·*–—-]\s|\d{1,2}[.)]\s)"#, options: .regularExpression) != nil
    }

    private static func append(_ next: String, to text: inout String, isWord: (String) -> Bool) {
        guard let last = text.last else { text = next; return }
        if "-‐\u{AD}".contains(last), text.dropLast().last?.isLetter == true, next.first?.isLowercase == true {
            let start = text.dropLast().reversed().prefix { $0.isLetter }
            let first = String(start.reversed()), second = String(next.prefix { $0.isLetter })
            let hyphenated = last != "\u{AD}" && !isWord(first + second) && isWord(first) && isWord(second)
            if !hyphenated { text.removeLast() }
            text += next
        } else if spaceless(last) && spaceless(next.first) {
            text += next
        } else {
            text += " " + next
        }
    }

    /// Chinese, Japanese, Thai, Lao, Burmese and Khmer do not put spaces
    /// between words. Korean does.
    private static func spaceless(_ c: Character?) -> Bool {
        guard let v = c?.unicodeScalars.first?.value else { return false }
        switch v {
        case 0x0E00...0x0EFF, 0x1000...0x109F, 0x1780...0x17FF,
             0x3000...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xFF00...0xFFEF:
            return true
        default:
            return false
        }
    }

    private static func isRightToLeft(_ text: String) -> Bool {
        guard let v = text.unicodeScalars.first(where: { $0.properties.isAlphabetic })?.value else { return false }
        return (0x0590...0x08FF).contains(v) || (0xFB1D...0xFEFC).contains(v)
    }
}
