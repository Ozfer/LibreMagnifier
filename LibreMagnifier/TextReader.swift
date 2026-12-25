import AVFoundation
import CoreImage
import NaturalLanguage
import SwiftUI
import Vision

/// Reads the text in a frozen image aloud, and offers it as large selectable type.
@MainActor
final class TextReader: NSObject, ObservableObject {

    @Published private(set) var recognisedText: String = ""
    @Published private(set) var isWorking = false
    @Published private(set) var isSpeaking = false
    /// The word being spoken, or where reading will carry on from.
    @Published private(set) var word: NSRange?

    /// 0...1, mapped onto the system's own min and max speaking rates.
    var rate: Double = 0.46

    private let synthesiser = AVSpeechSynthesizer()
    /// What is being said now, and where in the whole text it began.
    private var current: AVSpeechUtterance?
    private var offset = 0
    private var sentences: [NSRange] = []

    override init() {
        super.init()
        synthesiser.delegate = self
    }

    /// Runs OCR over a still image.
    /// - Parameter table: reads across each row instead of joining sentences.
    func recognise(in image: CIImage, table: Bool = false) async {
        isWorking = true
        defer { isWorking = false }
        let lines = await TextLine.read(image)
        load(table ? TableRows.join(lines)
             : Self.join(lines, aspect: image.extent.width / max(image.extent.height, 1)))
    }

    /// Printed lines as sentences and paragraphs.
    static func join(_ lines: [TextLine], aspect: CGFloat) -> String {
        let checker = UITextChecker()
        let language = UITextChecker.availableLanguages.first {
            $0.hasPrefix(NLLanguageRecognizer.dominantLanguage(for: lines.map(\.text).joined(separator: " "))?.rawValue ?? "-")
        }
        return Paragraphs.join(lines, aspect: aspect) { word in
            guard let language else { return true }
            return checker.rangeOfMisspelledWord(
                in: word, range: NSRange(location: 0, length: word.utf16.count),
                startingAt: 0, wrap: false, language: language).location == NSNotFound
        }
    }

    private func load(_ text: String) {
        halt()
        word = nil
        recognisedText = text
        let tokens = NLTokenizer(unit: .sentence)
        tokens.string = text
        sentences = tokens.tokens(for: text.startIndex..<text.endIndex).map { NSRange($0, in: text) }
    }

    // MARK: - Speaking

    /// Starts reading, or carries on from the word it was paused at.
    func speak() {
        let text = recognisedText as NSString
        let start = word?.location ?? 0
        guard start < text.length else { return }
        halt()

        Voice.prepareAudio()
        let utterance = Voice.utterance(text.substring(from: start), language: recognisedText, rate: rate)
        offset = start
        current = utterance
        synthesiser.speak(utterance)
        isSpeaking = true
    }

    /// Stops, keeping the place. The speech engine has a pause of its own, but
    /// it ignores a change of speed or place made while paused.
    func pause() { halt() }

    func togglePause() { isSpeaking ? pause() : speak() }

    /// Goes to the next sentence, or back to the start of this one, or to the
    /// one before when this one has only just begun.
    func skip(forward: Bool) {
        let here = word?.location ?? 0
        let target: NSRange?
        if forward {
            target = sentences.first { $0.location > here }
        } else {
            target = sentences.last { $0.location < here - 15 } ?? sentences.first
        }
        guard let target else { return }
        let speaking = isSpeaking
        halt()
        word = firstWord(of: target)
        if speaking { speak() }
    }

    var canSkipForward: Bool { sentences.contains { $0.location > (word?.location ?? 0) } }
    var canSkipBack: Bool { (word?.location ?? 0) > 0 }

    /// A new speed is heard at once rather than the next time.
    func rateChanged(to new: Double) {
        rate = new
        if isSpeaking { speak() }
    }

    private func firstWord(of sentence: NSRange) -> NSRange {
        let text = recognisedText as NSString
        let end = text.rangeOfCharacter(from: .whitespacesAndNewlines, range: sentence)
        return end.location == NSNotFound ? sentence
            : NSRange(location: sentence.location, length: end.location - sentence.location)
    }

    /// Speaks text that did not come from the current image, such as a
    /// history entry.
    func speakArbitrary(_ text: String) {
        load(text)
        speak()
    }

    private func halt() {
        // Forgotten first, so that its last messages are not taken for news.
        current = nil
        synthesiser.stopSpeaking(at: .immediate)
        isSpeaking = false
    }

    /// Stops, and starts from the top next time.
    func stopSpeaking() {
        halt()
        word = nil
    }

    func clear() { load("") }

    fileprivate func reached(_ range: NSRange, in id: ObjectIdentifier) {
        guard let current, ObjectIdentifier(current) == id else { return }
        word = NSRange(location: offset + range.location, length: range.length)
    }

    fileprivate func finished(_ id: ObjectIdentifier) {
        guard let current, ObjectIdentifier(current) == id else { return }
        self.current = nil
        isSpeaking = false
        word = nil
    }
}

extension TextReader: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        willSpeakRangeOfSpeechString characterRange: NSRange,
        utterance: AVSpeechUtterance
    ) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in self?.reached(characterRange, in: id) }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didFinish utterance: AVSpeechUtterance
    ) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in self?.finished(id) }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didCancel utterance: AVSpeechUtterance
    ) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in self?.finished(id) }
    }
}

/// Names the colour round a point.
enum ColourIdentifier {
    /// - Parameters:
    ///   - point: a point in `image.extent` coordinates.
    ///   - scale: how far the picture is zoomed in, since a smaller spot is
    ///     then being pointed at.
    static func describe(_ image: CIImage, at point: CGPoint, scale: CGFloat) -> String? {
        let e = image.extent
        let side = max(5, (min(e.width, e.height) / 50 / max(scale, 1)).rounded())
        let spot = CGRect(x: (point.x - side / 2).rounded(), y: (point.y - side / 2).rounded(), width: side, height: side)
            .intersection(e.integral)
        guard spot.width >= 1, spot.height >= 1, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let w = Int(spot.width), h = Int(spot.height)
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        FilterEngine.context.render(
            image, toBitmap: &pixels, rowBytes: w * 4, bounds: spot, format: .RGBA8, colorSpace: space)
        let c = ColourNames.usual(pixels)
        return text(ColourNames.nearest(r: c.r, g: c.g, b: c.b))
    }

    private static func text(_ name: ColourNames.Name) -> String {
        guard let shade = name.shade else { return L(name.base) }
        // Word order and endings differ between languages; brackets work in all.
        return AppLanguage.shared.isEnglish ? "\(shade) \(name.base)" : "\(L(name.base)) (\(L(shade)))"
    }
}
