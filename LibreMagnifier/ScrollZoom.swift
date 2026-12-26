import CoreImage
import SwiftUI

/// The part of the camera's picture that is shown. A camera zooms only into
/// its middle, so zooming in anywhere else is done by cutting that part out.
struct Closeup: Equatable, Sendable {
    /// 1 is the whole picture.
    private(set) var scale: CGFloat = 1
    /// Its top left corner, 0...1 of the whole picture.
    private(set) var corner = CGPoint.zero

    /// Where a point in what is shown lies in the whole picture, both 0...1.
    func whole(_ p: CGPoint) -> CGPoint {
        CGPoint(x: corner.x + p.x / scale, y: corner.y + p.y / scale)
    }

    /// Keeps what is at `p` where it is.
    mutating func zoom(to new: CGFloat, at p: CGPoint) {
        let still = whole(p)
        scale = max(new, 1)
        let most = 1 - 1 / scale
        corner = CGPoint(x: min(max(still.x - p.x / scale, 0), most), y: min(max(still.y - p.y / scale, 0), most))
    }

    func cut(_ image: CIImage) -> CIImage {
        guard scale > 1 else { return image }
        let e = image.extent
        // Core Image counts up from the bottom.
        let part = CGRect(x: e.minX + corner.x * e.width, y: e.maxY - (corner.y + 1 / scale) * e.height,
                          width: e.width / scale, height: e.height / scale).integral.intersection(e)
        return image.cropped(to: part).transformed(by: CGAffineTransform(translationX: -part.minX, y: -part.minY))
    }
}

/// Reports the scroll wheel, or two fingers on a trackpad, and where the
/// pointer is.
struct ScrollZoom: UIViewRepresentable {
    /// Is given how many times larger, and the place in this view.
    let action: (CGFloat, CGPoint) -> Void

    final class Catcher: UIView, UIGestureRecognizerDelegate {
        var action: (CGFloat, CGPoint) -> Void = { _, _ in }
        private var total = CGPoint.zero
        private lazy var wheel: UIPanGestureRecognizer = {
            let wheel = UIPanGestureRecognizer(target: self, action: #selector(turned))
            wheel.allowedScrollTypesMask = .all
            // Scrolling only, never fingers or a mouse button.
            wheel.allowedTouchTypes = []
            wheel.cancelsTouchesInView = false
            wheel.delegate = self
            return wheel
        }()

        // On the window, since the picture and the buttons lie over this view.
        override func willMove(toWindow new: UIWindow?) {
            super.willMove(toWindow: new)
            wheel.view?.removeGestureRecognizer(wheel)
            new?.addGestureRecognizer(wheel)
        }

        @objc private func turned() {
            guard wheel.state == .began || wheel.state == .changed else { return }
            let moved = wheel.translation(in: self)
            if wheel.state == .began { total = .zero }
            total.x += moved.x
            total.y += moved.y
            // The place it reports moves along with the scrolling.
            let place = wheel.location(in: self), pointer = CGPoint(x: place.x - total.x, y: place.y - total.y)
            wheel.setTranslation(.zero, in: self)
            if moved.y != 0 { action(exp(min(max(moved.y, -120), 120) / 160), pointer) }
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        /// Lists, such as the filters, scroll as usual.
        override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            var view = window?.hitTest(g.location(in: window), with: nil)
            while let v = view {
                if v is UIScrollView { return false }
                view = v.superview
            }
            return true
        }
    }

    func makeUIView(context: Context) -> Catcher { Catcher() }
    func updateUIView(_ view: Catcher, context: Context) { view.action = action }
}
