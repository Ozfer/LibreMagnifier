import CoreImage
import Vision

/// Steadies the picture up and down only, so a line of print stays at one
/// height while the phone is moved along it.
///
/// Used only from the capture queue.
final class LineSteadier: @unchecked Sendable {
    private static let context = CIContext()
    private static let margin: CGFloat = 0.08

    private var previous: CGImage?
    private var path: CGFloat = 0
    private var smooth: CGFloat = 0

    func reset() {
        previous = nil
        path = 0
        smooth = 0
    }

    func steady(_ image: CIImage) -> CIImage {
        let e = image.extent
        let scale = 320 / e.width
        let small = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let now = Self.context.createCGImage(small, from: small.extent.integral) else { return image }
        defer { previous = now }

        if let previous, previous.height == now.height, previous.width == now.width {
            let request = VNTranslationalImageRegistrationRequest(targetedCGImage: now)
            try? VNImageRequestHandler(cgImage: previous).perform([request])
            if let t = (request.results?.first as? VNImageTranslationAlignmentObservation)?.alignmentTransform {
                // The transform undoes the movement, so its opposite is the movement.
                let moved = -t.ty / scale
                if abs(moved) < e.height * 0.2 { path += moved } else { path = 0; smooth = 0 }
            }
        }

        // Follow slow, meant movement and leave out quick tremor, never
        // drifting further than the spare picture at the edges.
        smooth += (path - smooth) * 0.08
        let limit = e.height * Self.margin
        if smooth - path > limit { smooth = path + limit }
        if path - smooth > limit { smooth = path - limit }

        return image
            .transformed(by: CGAffineTransform(translationX: 0, y: smooth - path))
            .cropped(to: e.insetBy(dx: e.width * Self.margin, dy: limit))
    }
}
