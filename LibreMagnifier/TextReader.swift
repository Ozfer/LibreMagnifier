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
    func recognise(in image: CIImage) async {
        isWorking = true
        defer { isWorking = false }
        let lines = await TextLine.read(image)
        let checker = UITextChecker()
        let language = UITextChecker.availableLanguages.first {
            $0.hasPrefix(NLLanguageRecognizer.dominantLanguage(for: lines.map(\.text).joined(separator: " "))?.rawValue ?? "-")
        }
        load(Paragraphs.join(lines, aspect: image.extent.width / max(image.extent.height, 1)) { word in
            guard let language else { return true }
            return checker.rangeOfMisspelledWord(
                in: word, range: NSRange(location: 0, length: word.utf16.count),
                startingAt: 0, wrap: false, language: language).location == NSNotFound
        })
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

        // Mixing with others means the magnifier does not silence music or a call.
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)

        let utterance = AVSpeechUtterance(string: text.substring(from: start))
        utterance.rate = AVSpeechUtteranceMinimumSpeechRate
            + Float(rate) * (AVSpeechUtteranceMaximumSpeechRate - AVSpeechUtteranceMinimumSpeechRate)
        // Read each language in a voice that speaks it.
        if let language = NLLanguageRecognizer.dominantLanguage(for: recognisedText)?.rawValue,
           !(Locale.current.identifier(.bcp47).hasPrefix(language)),
           let voice = AVSpeechSynthesisVoice(language: language) {
            utterance.voice = voice
        }
        utterance.prefersAssistiveTechnologySettings = true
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

/// Names the colour under a point.
enum ColourIdentifier {

    private static let names: [(name: String, hue: ClosedRange<Double>)] = [
        ("Red",     0...14), ("Orange", 14...40),  ("Yellow", 40...65),
        ("Green",   65...165), ("Cyan",  165...195), ("Blue",  195...255),
        ("Purple",  255...290), ("Magenta", 290...330), ("Red", 330...360)
    ]

    /// - Parameter point: a point in `image.extent` coordinates.
    static func describe(_ image: CIImage, at point: CGPoint) -> String? {
        let rect = CGRect(x: point.x, y: point.y, width: 1, height: 1)
        var bitmap = [UInt8](repeating: 0, count: 4)

        FilterEngine.context.render(
            image,
            toBitmap: &bitmap,
            rowBytes: 4,
            bounds: rect,
            format: .RGBA8,
            colorSpace: CGColorSpaceCreateDeviceRGB()
        )

        let r = Double(bitmap[0]) / 255
        let g = Double(bitmap[1]) / 255
        let b = Double(bitmap[2]) / 255
        return name(r: r, g: g, b: b)
    }

    static func name(r: Double, g: Double, b: Double) -> String {
        let maxC = max(r, g, b), minC = min(r, g, b)
        let delta = maxC - minC
        let lightness = (maxC + minC) / 2

        if delta < 0.08 {
            switch lightness {
            case ..<0.12:  return L("Black")
            case ..<0.32:  return qualified("Grey", ["Dark"])
            case ..<0.68:  return L("Grey")
            case ..<0.90:  return qualified("Grey", ["Pale"])
            default:       return L("White")
            }
        }

        var hue: Double
        switch maxC {
        case r:  hue = 60 * (((g - b) / delta).truncatingRemainder(dividingBy: 6))
        case g:  hue = 60 * (((b - r) / delta) + 2)
        default: hue = 60 * (((r - g) / delta) + 4)
        }
        if hue < 0 { hue += 360 }

        let base = names.first { $0.hue.contains(hue) }?.name ?? "Grey"
        let saturation = delta / (1 - abs(2 * lightness - 1))

        var qualifiers: [String] = []
        if lightness < 0.28 { qualifiers.append("Dark") }
        if lightness > 0.78 { qualifiers.append("Pale") }
        if saturation < 0.35 { qualifiers.append("Muted") }

        // "Dark Muted Orange" is a long-winded way of saying Brown.
        if base == "Orange", lightness < 0.42 { return L("Brown") }
        return qualified(base, qualifiers)
    }

    private static func qualified(_ base: String, _ qualifiers: [String]) -> String {
        guard !qualifiers.isEmpty else { return L(base) }

        // Word order and endings differ between languages; brackets work in all.
        if AppLanguage.shared.isEnglish {
            return (qualifiers + [base]).joined(separator: " ")
        }
        return "\(L(base)) (\(qualifiers.map { L($0) }.joined(separator: ", ")))"
    }
}
