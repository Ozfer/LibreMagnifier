import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import Vision

/// Flattens a page photographed at an angle. The page is found by itself, and
/// the corners can be dragged when it is not found quite right.
struct StraightenView: View {
    let image: CIImage
    let done: (CIImage) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var preview: CGImage?
    /// Top left, top right, bottom right, bottom left; 0...1 from the top left.
    @State private var corners: [CGPoint] = Self.wholePicture
    @State private var start: [CGPoint]?

    private static let wholePicture = [
        CGPoint(x: 0.08, y: 0.08), CGPoint(x: 0.92, y: 0.08),
        CGPoint(x: 0.92, y: 0.92), CGPoint(x: 0.08, y: 0.92)
    ]

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let fit = min(geo.size.width / image.extent.width, geo.size.height / image.extent.height)
                let size = CGSize(width: image.extent.width * fit, height: image.extent.height * fit)
                ZStack(alignment: .topLeading) {
                    if let preview { Image(decorative: preview, scale: 1).resizable() }
                    Path { p in
                        p.addLines(corners.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) })
                        p.closeSubpath()
                    }
                    .stroke(.yellow, lineWidth: 4)
                    ForEach(0..<4, id: \.self) { i in handle(i, size) }
                }
                .frame(width: size.width, height: size.height)
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
            }
            .environment(\.layoutDirection, .leftToRight)
            .padding(28)
            .background(.black)
            .navigationTitle(L("Straighten"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        done(Self.straighten(image, corners))
                        dismiss()
                    }
                }
            }
        }
        .task {
            preview = FilterEngine.context.createCGImage(image, from: image.extent)
            if let found = await Self.findPage(image) { withMotion { corners = found } }
        }
    }

    private func handle(_ i: Int, _ size: CGSize) -> some View {
        Circle()
            .fill(.yellow)
            .overlay(Circle().stroke(.black, lineWidth: 3))
            .frame(width: 34, height: 34)
            .padding(16)
            .contentShape(Rectangle())
            .position(x: corners[i].x * size.width, y: corners[i].y * size.height)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        let from = start ?? corners
                        start = from
                        move(i, from: from[i], value.translation.width / size.width,
                             value.translation.height / size.height)
                    }
                    .onEnded { _ in start = nil })
            .accessibilityElement()
            .accessibilityLabel(L("Corner %d", i + 1))
            .accessibilityValue(place(i))
            // The same without dragging, for VoiceOver and Switch Control.
            .accessibilityAction(named: L("Up")) { nudge(i, 0, -0.02) }
            .accessibilityAction(named: L("Down")) { nudge(i, 0, 0.02) }
            .accessibilityAction(named: L("Left")) { nudge(i, -0.02, 0) }
            .accessibilityAction(named: L("Right")) { nudge(i, 0.02, 0) }
    }

    private func move(_ i: Int, from: CGPoint, _ x: CGFloat, _ y: CGFloat) {
        corners[i] = CGPoint(x: min(max(from.x + x, 0), 1), y: min(max(from.y + y, 0), 1))
    }

    private func nudge(_ i: Int, _ x: CGFloat, _ y: CGFloat) {
        move(i, from: corners[i], x, y)
        UIAccessibility.post(notification: .announcement, argument: place(i))
    }

    /// Across, then down.
    private func place(_ i: Int) -> String {
        [corners[i].x, corners[i].y].map { Double($0).formatted(.percent.precision(.fractionLength(0))) }
            .joined(separator: ", ")
    }

    static func findPage(_ image: CIImage) async -> [CGPoint]? {
        await Task.detached(priority: .userInitiated) { () -> [CGPoint]? in
            let request = VNDetectDocumentSegmentationRequest()
            try? VNImageRequestHandler(ciImage: image).perform([request])
            guard let page = request.results?.first, page.confidence > 0.5 else { return nil }
            return [page.topLeft, page.topRight, page.bottomRight, page.bottomLeft]
                .map { CGPoint(x: $0.x, y: 1 - $0.y) }
        }.value
    }

    static func straighten(_ image: CIImage, _ corners: [CGPoint]) -> CIImage {
        let e = image.extent
        let p = corners.map { CGPoint(x: e.minX + $0.x * e.width, y: e.maxY - $0.y * e.height) }
        let f = CIFilter.perspectiveCorrection()
        f.inputImage = image
        f.topLeft = p[0]; f.topRight = p[1]; f.bottomRight = p[2]; f.bottomLeft = p[3]
        // Drawn once here, so later steps start from an ordinary picture.
        guard let out = f.outputImage,
              let flat = FilterEngine.context.createCGImage(out, from: out.extent) else { return image }
        return CIImage(cgImage: flat)
    }
}
