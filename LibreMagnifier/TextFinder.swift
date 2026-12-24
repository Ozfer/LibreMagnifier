import CoreImage
import SwiftUI
import Vision

/// Finds typed text in the picture, live or frozen, and says where it is.
@MainActor
final class TextFinder: ObservableObject {
    @Published var query = ""
    /// Matches as 0...1 rectangles measured from the picture's top left.
    @Published private(set) var matches: [CGRect] = []

    /// One pass. Returns true when something has just come into view.
    func search(_ image: CIImage) async -> Bool {
        let wanted = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty else { matches = []; return false }

        let found = await Task.detached(priority: .userInitiated) { () -> [CGRect] in
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.automaticallyDetectsLanguage = true
            request.customWords = [wanted]
            try? VNImageRequestHandler(ciImage: image).perform([request])
            var boxes: [CGRect] = []
            for observation in request.results ?? [] {
                guard let line = observation.topCandidates(1).first else { continue }
                var from = line.string.startIndex
                while let range = line.string.range(
                    of: wanted, options: [.caseInsensitive, .diacriticInsensitive],
                    range: from..<line.string.endIndex) {
                    let box = (try? line.boundingBox(for: range))?.boundingBox ?? observation.boundingBox
                    boxes.append(CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height))
                    from = range.upperBound
                }
            }
            return boxes
        }.value

        guard query.trimmingCharacters(in: .whitespacesAndNewlines) == wanted else { return false }
        let new = matches.isEmpty && !found.isEmpty
        matches = found
        return new
    }

    func clear() {
        query = ""
        matches = []
    }
}

/// Boxes drawn over a picture that fills the view.
struct MatchBoxes: View {
    let matches: [CGRect]
    let imageSize: CGSize

    var body: some View {
        GeometryReader { geo in
            let fill = max(geo.size.width / imageSize.width, geo.size.height / imageSize.height)
            let w = imageSize.width * fill, h = imageSize.height * fill
            let left = (geo.size.width - w) / 2, top = (geo.size.height - h) / 2
            ForEach(matches.indices, id: \.self) { i in
                let m = matches[i]
                RoundedRectangle(cornerRadius: 5)
                    .stroke(.black, lineWidth: 7)
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(.yellow, lineWidth: 4))
                    .frame(width: m.width * w + 10, height: m.height * h + 10)
                    .position(x: left + m.midX * w, y: top + m.midY * h)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
