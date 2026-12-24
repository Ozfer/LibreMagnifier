import AVFoundation
import CoreImage
import SwiftUI
import Vision

/// Reads the text in a frozen image aloud, and offers it as large selectable type.
///
/// "Read Aloud" is a paid Pro feature in BigMagnify and several others. It is
/// built entirely on Vision and AVSpeechSynthesizer, both of which ship with
/// iOS, so there is nothing to charge for.
@MainActor
final class TextReader: NSObject, ObservableObject {

    @Published private(set) var recognisedText: String = ""
    @Published private(set) var isWorking = false
    @Published private(set) var isSpeaking = false

    private let synthesiser = AVSpeechSynthesizer()

    override init() {
        super.init()
        synthesiser.delegate = self
    }

    /// Runs OCR over a still image.
    func recognise(in image: CIImage) async {
        isWorking = true
        defer { isWorking = false }

        let text: String = await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { request, _ in
                let observations = request.results as? [VNRecognizedTextObservation] ?? []
                let lines = observations.compactMap { $0.topCandidates(1).first?.string }
                continuation.resume(returning: lines.joined(separator: "\n"))
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true

            let handler = VNImageRequestHandler(ciImage: image, options: [:])
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try handler.perform([request])
                } catch {
                    continuation.resume(returning: "")
                }
            }
        }

        recognisedText = text
    }

    func speak() {
        guard !recognisedText.isEmpty else { return }

        // Mixing with others means the magnifier does not silence music or a call.
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)

        let utterance = AVSpeechUtterance(string: recognisedText)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.92
        utterance.prefersAssistiveTechnologySettings = true
        synthesiser.speak(utterance)
        isSpeaking = true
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

/// Names the colour under a point. Sold as "Identify Color" in paid magnifiers;
/// genuinely useful for anyone matching clothes or reading a status LED.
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
            case ..<0.12:  return "Black"
            case ..<0.32:  return "Dark Grey"
            case ..<0.68:  return "Grey"
            case ..<0.90:  return "Light Grey"
            default:       return "White"
            }
        }

        var hue: Double
        switch maxC {
        case r:  hue = 60 * (((g - b) / delta).truncatingRemainder(dividingBy: 6))
        case g:  hue = 60 * (((b - r) / delta) + 2)
        default: hue = 60 * (((r - g) / delta) + 4)
        }
        if hue < 0 { hue += 360 }

        let base = names.first { $0.hue.contains(hue) }?.name ?? "Colour"
        let saturation = delta / (1 - abs(2 * lightness - 1))

        var qualifiers: [String] = []
        if lightness < 0.28 { qualifiers.append("Dark") }
        if lightness > 0.78 { qualifiers.append("Light") }
        if saturation < 0.35 { qualifiers.append("Muted") }

        // "Dark Muted Orange" is a long-winded way of saying Brown.
        if base == "Orange", lightness < 0.42 { return "Brown" }

        return (qualifiers + [base]).joined(separator: " ")
    }
}
