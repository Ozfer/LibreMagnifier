import CoreGraphics
import CoreImage

/// Joins the label of a turning bottle into one flat picture.
///
/// Only the middle of a round label faces the camera squarely. So a thin slice
/// is taken from the middle of each picture, as wide as the label has moved
/// since the last one. Side by side, the slices are the label laid flat.
final class LabelUnroller {
    private struct Slice {
        var image: CGImage
        /// Where it starts along the label, and how far it has slipped across.
        var along: CGFloat
        var across: CGFloat
    }
    private struct Patch {
        var pixels: [Float]
        var small: [Float]
    }

    private let context: CIContext
    private var slices: [Slice] = []
    private var key: Patch?
    private var sideways: Bool?
    private var position: CGFloat = 0, slip: CGFloat = 0
    private var low: CGFloat = 0, high: CGFloat = 0
    private var size = CGSize.zero
    private var misses = 0
    private var lastMove: CGFloat = 0

    /// True while the label is moving too fast to follow.
    private(set) var lost = false
    /// How much has been joined, counted in widths of the picture.
    var length: CGFloat { size == .zero ? 0 : (high - low) / min(size.width, size.height) }

    /// Side of the square that is followed, as a share of the picture.
    static let window: CGFloat = 0.42
    private static let n = 168, coarse = 4
    private static let longest: CGFloat = 8

    init(context: CIContext) { self.context = context }

    /// Returns true when the picture added something new.
    @discardableResult
    func add(_ image: CIImage) -> Bool {
        let e = image.extent
        if size != e.size {
            // Turning the phone starts again: the slices would not fit.
            reset()
            size = e.size
        }
        guard length < Self.longest else { return false }
        let side = min(e.width, e.height) * Self.window
        let patch = self.patch(of: image, side: side)
        guard let key else { self.key = patch; return false }
        guard let move = Self.shift(from: key, to: patch, sideways: sideways) else { return miss(patch, image, side) }

        let scale = side / CGFloat(Self.n)
        let x = move.x * scale, y = move.y * scale
        guard max(abs(x), abs(y)) >= side * 0.05 else { misses = 0; lost = false; return false }
        if sideways == nil {
            sideways = abs(x) >= abs(y)
            low = -reach; high = -reach
            position = 0
        }
        misses = 0
        lost = false
        self.key = patch
        return advance(by: sideways! ? x : y, across: sideways! ? y : x, image)
    }

    func reset() {
        slices = []; key = nil; sideways = nil
        position = 0; slip = 0; low = 0; high = 0
        misses = 0; lastMove = 0; lost = false; size = .zero
    }

    /// Half of the width taken around the middle.
    private var reach: CGFloat { (min(size.width, size.height) * 0.05).rounded() }

    private func miss(_ patch: Patch, _ image: CIImage, _ side: CGFloat) -> Bool {
        misses += 1
        lost = misses > 3
        // Nothing joined yet: the bottle has only just been held up.
        if slices.isEmpty, misses > 3 { misses = 0; key = patch; return false }
        // Carry on from here rather than wait for a part that has gone by.
        guard misses > 12, sideways != nil, lastMove != 0 else { return false }
        misses = 0
        key = patch
        return advance(by: lastMove > 0 ? side * 0.3 : -side * 0.3, across: 0, image)
    }

    private func advance(by along: CGFloat, across: CGFloat, _ image: CIImage) -> Bool {
        lastMove = along
        // The label moving left means the middle moves right along it.
        position -= along
        let most = (sideways! ? size.height : size.width) * 0.12
        slip = min(max(slip + across, -most), most)

        let first = slices.isEmpty
        let from: CGFloat, to: CGFloat
        if first {
            from = position - reach; to = position + reach
            low = from.rounded(); high = low
        } else if position + reach > high {
            from = high; to = position + reach
        } else if position - reach < low {
            from = position - reach; to = low
        } else {
            return false
        }
        let a = from.rounded(), b = to.rounded()
        guard b > a else { return false }

        let e = image.extent
        // Where this slice lies in the picture, counted from its top left.
        let start = (sideways! ? e.width : e.height) / 2 + a - position
        let rect = sideways!
            ? CGRect(x: e.minX + start.rounded(), y: e.minY, width: b - a, height: e.height)
            : CGRect(x: e.minX, y: e.maxY - start.rounded() - (b - a), width: e.width, height: b - a)
        guard let cut = context.createCGImage(image, from: rect) else { return false }
        slices.append(Slice(image: cut, along: a, across: slip.rounded()))
        if first { low = a; high = b } else { low = min(low, a); high = max(high, b) }
        return true
    }

    /// The label so far, no longer than `limit` on its long side.
    func picture(limit: CGFloat = 12000) -> CGImage? {
        guard let sideways, !slices.isEmpty else { return nil }
        let across = sideways ? size.height : size.width
        let least = slices.map(\.across).min()!, most = slices.map(\.across).max()!
        // Cut to the part that every slice has.
        let depth = across - (most - least)
        let full = sideways ? CGSize(width: high - low, height: depth) : CGSize(width: depth, height: high - low)
        let scale = min(1, limit / max(full.width, full.height))
        guard let canvas = CGContext(
            data: nil, width: max(1, Int(full.width * scale)), height: max(1, Int(full.height * scale)),
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        canvas.interpolationQuality = .high
        canvas.scaleBy(x: scale, y: scale)
        for s in slices {
            let w = CGFloat(s.image.width), h = CGFloat(s.image.height)
            // A slice that slipped down is drawn that much higher. Core
            // Graphics counts from the bottom.
            let rect = sideways
                ? CGRect(x: s.along - low, y: full.height + (s.across - least) - h, width: w, height: h)
                : CGRect(x: least - s.across, y: full.height - (s.along - low) - h, width: w, height: h)
            canvas.draw(s.image, in: rect)
        }
        return canvas.makeImage()
    }

    // MARK: - Following the label

    private func patch(of image: CIImage, side: CGFloat) -> Patch {
        let n = Self.n, e = image.extent
        let scale = CGFloat(n) / side
        let square = CGRect(x: e.midX - side / 2, y: e.midY - side / 2, width: side, height: side)
        let shrunk = image.cropped(to: square)
            .transformed(by: CGAffineTransform(translationX: -square.minX, y: -square.minY))
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale), highQualityDownsample: true)
        var bytes = [UInt8](repeating: 0, count: n * n * 4)
        context.render(shrunk, toBitmap: &bytes, rowBytes: n * 4, bounds: CGRect(x: 0, y: 0, width: n, height: n),
                       format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        let grey = (0..<n * n).map { i in
            Float(bytes[i * 4]) * 0.3 + Float(bytes[i * 4 + 1]) * 0.6 + Float(bytes[i * 4 + 2]) * 0.1
        }
        let c = Self.coarse, m = n / c
        var small = [Float](repeating: 0, count: m * m)
        for y in 0..<m { for x in 0..<m {
            var sum: Float = 0
            for v in 0..<c { for u in 0..<c { sum += grey[(y * c + v) * n + x * c + u] } }
            small[y * m + x] = sum / Float(c * c)
        } }
        return Patch(pixels: grey, small: small)
    }

    /// How far the contents moved, right and down, in patch pixels. Nil when
    /// the two do not match well anywhere.
    private static func shift(from a: Patch, to b: Patch, sideways: Bool?) -> CGPoint? {
        let m = n / coarse, far = m * 2 / 5, slack = 3
        let xs = sideways == false ? -slack...slack : -far...far
        let ys = sideways == true ? -slack...slack : -far...far
        var best = (cost: Float.infinity, x: 0, y: 0)
        for y in ys { for x in xs {
            let c = cost(a.small, b.small, m, x, y, step: 1)
            if c < best.cost { best = (c, x, y) }
        } }
        guard best.cost < 0.55 else { return nil }

        let cx = best.x * coarse, cy = best.y * coarse
        best.cost = .infinity
        for y in cy - coarse...cy + coarse { for x in cx - coarse...cx + coarse {
            let c = cost(a.pixels, b.pixels, n, x, y, step: 2)
            if c < best.cost { best = (c, x, y) }
        } }
        guard best.cost < 0.6 else { return nil }

        // Between whole pixels: the bottom of a parabola through three costs.
        func fraction(_ before: Float, _ after: Float) -> CGFloat {
            let bend = before + after - 2 * best.cost
            return bend > 1e-6 ? CGFloat(min(max((before - after) / (2 * bend), -0.5), 0.5)) : 0
        }
        let (x, y) = (best.x, best.y)
        return CGPoint(
            x: CGFloat(x) + fraction(cost(a.pixels, b.pixels, n, x - 1, y, step: 2), cost(a.pixels, b.pixels, n, x + 1, y, step: 2)),
            y: CGFloat(y) + fraction(cost(a.pixels, b.pixels, n, x, y - 1, step: 2), cost(a.pixels, b.pixels, n, x, y + 1, step: 2)))
    }

    /// 0 for a perfect match, about 1 for no likeness: one minus the
    /// correlation, so a change of light does not matter.
    private static func cost(_ a: [Float], _ b: [Float], _ n: Int, _ dx: Int, _ dy: Int, step: Int) -> Float {
        let x0 = max(0, -dx), x1 = min(n, n - dx), y0 = max(0, -dy), y1 = min(n, n - dy)
        guard x1 - x0 > n / 4, y1 - y0 > n / 4 else { return .infinity }
        var sa: Float = 0, sb: Float = 0, aa: Float = 0, bb: Float = 0, ab: Float = 0, k: Float = 0
        a.withUnsafeBufferPointer { a in b.withUnsafeBufferPointer { b in
            for y in stride(from: y0, to: y1, by: step) {
                let ra = y * n, rb = (y + dy) * n + dx
                for x in stride(from: x0, to: x1, by: step) {
                    let p = a[ra + x], q = b[rb + x]
                    sa += p; sb += q; aa += p * p; bb += q * q; ab += p * q; k += 1
                }
            }
        } }
        let va = aa - sa * sa / k, vb = bb - sb * sb / k
        // Plain areas have nothing to follow.
        guard va / k > 6, vb / k > 6 else { return .infinity }
        return 1 - (ab - sa * sb / k) / (va * vb).squareRoot()
    }
}
