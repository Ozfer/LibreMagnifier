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

    /// 0...1, mapped onto the system's own min and max speaking rates.
    var rate: Double = 0.46

    private let synthesiser = AVSpeechSynthesizer()

    override init() {
        super.init()
        synthesiser.delegate = self
    }

    /// Runs OCR over a still image.
    func recognise(in image: CIImage) async {
        isWorking = true
        defer { isWorking = false }

        // Results are read after perform returns. Resuming from the request's
        // own handler as well would resume twice when Vision fails, and crash.
        let text = await Task.detached(priority: .userInitiated) { () -> String in
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.automaticallyDetectsLanguage = true
            try? VNImageRequestHandler(ciImage: image, options: [:]).perform([request])
            return (request.results ?? [])
                .compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: "\n")
        }.value

        recognisedText = text
    }

    func speak() {
        guard !recognisedText.isEmpty else { return }

        // Mixing with others means the magnifier does not silence music or a call.
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)

        let utterance = AVSpeechUtterance(string: recognisedText)
        utterance.rate = AVSpeechUtteranceMinimumSpeechRate
            + Float(rate) * (AVSpeechUtteranceMaximumSpeechRate - AVSpeechUtteranceMinimumSpeechRate)
        // Read each language in a voice that speaks it.
        if let language = NLLanguageRecognizer.dominantLanguage(for: recognisedText)?.rawValue,
           !(Locale.current.identifier(.bcp47).hasPrefix(language)),
           let voice = AVSpeechSynthesisVoice(language: language) {
            utterance.voice = voice
        }
        utterance.prefersAssistiveTechnologySettings = true
        synthesiser.speak(utterance)
        isSpeaking = true
    }

    /// Speaks text that did not come from the current image, such as a
    /// history entry.
    func speakArbitrary(_ text: String) {
        recognisedText = text
        speak()
    }

    func stopSpeaking() {
        synthesiser.stopSpeaking(at: .immediate)
        isSpeaking = false
    }

    func clear() {
        stopSpeaking()
        recognisedText = ""
    }
}

extension TextReader: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didFinish utterance: AVSpeechUtterance
    ) {
        Task { @MainActor [weak self] in self?.isSpeaking = false }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didCancel utterance: AVSpeechUtterance
    ) {
        Task { @MainActor [weak self] in self?.isSpeaking = false }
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
        if Bundle.main.preferredLocalizations.first?.hasPrefix("en") == true {
            return (qualifiers + [base]).joined(separator: " ")
        }
        return "\(L(base)) (\(qualifiers.map { L($0) }.joined(separator: ", ")))"
    }
}
