import SwiftUI

/// Draws a box round the part to be read. Everything outside it is dimmed.
struct MarkPart: View {
    /// Given the box, measured in the view.
    let done: (CGRect) -> Void
    @State private var box: CGRect?

    var body: some View {
        ZStack {
            Path { p in
                p.addRect(CGRect(x: -2000, y: -2000, width: 8000, height: 8000))
                if let box { p.addRect(box) }
            }
            .fill(.black.opacity(box == nil ? 0.25 : 0.55), style: FillStyle(eoFill: true))
            if let box {
                Path(box).stroke(.black, lineWidth: 9)
                Path(box).stroke(.yellow, lineWidth: 5)
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 4)
                .onChanged { box = Self.box($0.startLocation, $0.location) }
                .onEnded {
                    let drawn = Self.box($0.startLocation, $0.location)
                    box = nil
                    // Smaller than that is a slip of the finger.
                    if drawn.width > 30, drawn.height > 14 { done(drawn) }
                })
        .environment(\.layoutDirection, .leftToRight)
    }

    static func box(_ a: CGPoint, _ b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }
}
