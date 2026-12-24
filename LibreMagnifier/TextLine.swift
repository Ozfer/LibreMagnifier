import CoreImage
import Vision

/// A line of print and where it is, measured 0...1 from the picture's top left.
struct TextLine: Sendable {
    var text: String
    var box: CGRect

    static func read(_ image: CIImage) async -> [TextLine] {
        await Task.detached(priority: .userInitiated) { () -> [TextLine] in
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.automaticallyDetectsLanguage = true
            try? VNImageRequestHandler(ciImage: image).perform([request])
            return (request.results ?? []).compactMap { seen in
                guard let text = seen.topCandidates(1).first?.string else { return nil }
                let b = seen.boundingBox
                return TextLine(text: text, box: CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height))
            }
        }.value
    }
}
