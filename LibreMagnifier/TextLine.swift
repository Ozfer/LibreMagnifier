import CoreImage
import Vision

/// A line of print and where it is, measured 0...1 from the picture's top left.
struct TextLine: Sendable {
    var text: String
    var box: CGRect
    /// How far it falls from left to right on a page held at a slant.
    var slope: CGFloat = 0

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
                let across = seen.topRight.x - seen.topLeft.x
                return TextLine(
                    text: text, box: CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height),
                    slope: across > 0.02 ? (seen.topLeft.y - seen.topRight.y) / across : 0)
            }
        }.value
    }
}
