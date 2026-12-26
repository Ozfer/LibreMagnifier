import CoreImage
import SwiftUI

/// Renders a `CIImage` with the current filter applied.
///
/// Frames are converted to `CGImage` through the one shared `CIContext`. A
/// magnifier is judged on how sharp the image is, not how many frames a second
/// it draws, so correctness is worth more here than a Metal view.
struct ImageCanvas: View {
    let image: CIImage?
    let filter: MagnifierFilter
    let brightness: Double
    let contrast: Double
    var strength: Double = 1
    let orientation: Image.Orientation

    var body: some View {
        GeometryReader { geo in
            if let cg = render() {
                Image(decorative: cg, scale: 1, orientation: orientation)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: geo.size.width, height: geo.size.height)
            } else {
                Color.black
            }
        }
    }

    private func render() -> CGImage? {
        guard let image else { return nil }
        let filtered = FilterEngine.apply(
            filter, to: image, brightness: brightness, contrast: contrast, strength: strength)
        return FilterEngine.context.createCGImage(filtered, from: filtered.extent)
    }
}

/// The horizontal line some low-vision readers use to keep their place.
struct ReadingGuide: View {
    @Binding var position: Double
    /// How far apart the two lines are.
    let gap: Double
    /// Where the guide was when the finger came down.
    @State private var start: Double?

    var body: some View {
        GeometryReader { geo in
            let band = gap + 4
            let top = min(max(0, geo.size.height * position - band / 2), max(0, geo.size.height - band))
            VStack(spacing: 0) {
                Color.black.opacity(0.55).frame(height: top)
                Rectangle().fill(.yellow).frame(height: 2)
                Color.clear.frame(height: gap)
                Rectangle().fill(.yellow).frame(height: 2)
                Color.black.opacity(0.55)
            }
            .allowsHitTesting(false)
            .overlay(alignment: .top) {
                // Only near the lines, so touches elsewhere reach the picture,
                // but always enough to get a finger on.
                let grip = min(max(band / 2, 22), 45)
                let slack = max(0, 22 - band / 2)
                VStack(spacing: 0) {
                    handle(height: grip, in: geo.size.height)
                    Spacer(minLength: 0)
                    handle(height: grip, in: geo.size.height)
                }
                .frame(height: band + slack * 2)
                .offset(y: top - slack)
            }
        }
        .ignoresSafeArea()
    }

    private func handle(height: Double, in whole: Double) -> some View {
        Color.clear
            .frame(height: height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(coordinateSpace: .global)
                    .onChanged { value in
                        let from = start ?? position
                        start = from
                        position = min(max(from + value.translation.height / whole, 0.05), 0.95)
                    }
                    .onEnded { _ in start = nil }
            )
    }
}
