import CoreImage
import SwiftUI

/// Feeds camera pictures to the unroller away from the main thread.
@MainActor
final class RoundLabel: ObservableObject {
    @Published private(set) var isActive = false
    @Published private(set) var lost = false
    @Published private(set) var preview: CGImage?

    private var unroller = LabelUnroller(context: FilterEngine.context)
    private let queue = DispatchQueue(label: "dev.libremagnifier.label", qos: .userInitiated)
    private var busy = false
    private var added = 0

    func start() {
        unroller = LabelUnroller(context: FilterEngine.context)
        preview = nil
        lost = false
        added = 0
        isActive = true
    }

    func add(_ image: CIImage) {
        guard isActive, !busy else { return }
        busy = true
        added += 1
        let unroller = unroller, drawPreview = added % 8 == 0
        queue.async {
            unroller.add(image)
            let preview = drawPreview ? unroller.picture(limit: 900) : nil
            let lost = unroller.lost
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                busy = false
                guard isActive, unroller === self.unroller else { return }
                if self.lost != lost { self.lost = lost }
                if let preview { self.preview = preview }
            }
        }
    }

    /// The flat label, or nil when too little of it was seen.
    func finish() async -> CIImage? {
        isActive = false
        let unroller = unroller
        return await withCheckedContinuation { done in
            queue.async {
                let picture = unroller.length > 0.3 ? unroller.picture() : nil
                done.resume(returning: picture.map { CIImage(cgImage: $0) })
            }
        }
    }

    func cancel() { isActive = false }
}

/// Shows where to hold the label and how much has been joined so far.
struct RoundLabelGuide: View {
    @ObservedObject var label: RoundLabel
    let imageSize: CGSize?

    var body: some View {
        GeometryReader { geo in
            let size = imageSize ?? geo.size
            let fill = max(geo.size.width / size.width, geo.size.height / size.height)
            let side = min(size.width, size.height) * fill * LabelUnroller.window
            RoundedRectangle(cornerRadius: 10)
                .stroke(.black, lineWidth: 8)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(label.lost ? .red : .yellow, lineWidth: 4))
                .frame(width: side, height: side)
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
