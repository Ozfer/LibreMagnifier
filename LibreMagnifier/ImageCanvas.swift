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

    var body: some View {
        GeometryReader { geo in
            let y = geo.size.height * position
            ZStack(alignment: .top) {
                Color.black.opacity(0.55)
                    .frame(height: max(0, y - 44))

                VStack(spacing: 0) {
                    Spacer().frame(height: max(0, y - 44))
                    Rectangle().fill(.yellow).frame(height: 2)
                    Color.clear.frame(height: 86)
                    Rectangle().fill(.yellow).frame(height: 2)
                    Color.black.opacity(0.55)
                }
            }
            .compositingGroup()
            .allowsHitTesting(false)
            .overlay(alignment: .top) {
                // Only the band itself, so taps elsewhere reach the picture.
                Color.clear
                    .frame(height: 90)
                    .contentShape(Rectangle())
                    .offset(y: y - 44)
                    .gesture(
                        DragGesture(coordinateSpace: .global)
                            .onChanged { value in
                                position = min(max(value.location.y / geo.size.height, 0.05), 0.95)
                            }
                    )
            }
        }
        .ignoresSafeArea()
    }
}
