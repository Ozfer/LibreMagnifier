import CoreImage
import SwiftUI
import UniformTypeIdentifiers

/// A photo, screenshot or PDF sent here from another app.
struct Incoming {
    /// Enough for a long letter or a manual without filling the memory.
    static let mostPages = 100

    private let data: Data
    private let pdf: CGPDFDocument?
    /// How many pages the document has. A picture has one.
    let count: Int

    /// - Returns: nil when it is neither a picture nor a PDF that opens
    ///   without a password.
    init?(_ url: URL) {
        let allowed = url.startAccessingSecurityScopedResource()
        defer {
            if allowed { url.stopAccessingSecurityScopedResource() }
            Self.removeCopy(url)
        }
        guard let data = try? Data(contentsOf: url) else { return nil }
        self.init(data)
    }

    init?(_ data: Data) {
        self.data = data
        if data.prefix(1024).range(of: Data("%PDF".utf8)) != nil {
            guard let provider = CGDataProvider(data: data as CFData), let pdf = CGPDFDocument(provider),
                  pdf.isUnlocked, pdf.numberOfPages > 0 else { return nil }
            self.pdf = pdf
            count = pdf.numberOfPages
        } else {
            guard CIImage(data: data) != nil else { return nil }
            pdf = nil
            count = 1
        }
    }

    func page(_ number: Int) async -> CIImage? {
        await Task.detached(priority: .userInitiated) { () -> CIImage? in
            guard let pdf else {
                // Phones store photos sideways with a tag saying which way is up.
                return CIImage(data: data, options: [.applyOrientationProperty: true])
            }
            guard let page = pdf.page(at: number) else { return nil }
            // Drawn large, to stay sharp when magnified, and kept packed.
            return Self.draw(page).flatMap { CIImage(data: $0) }
        }.value
    }

    private static func draw(_ page: CGPDFPage, longest: CGFloat = 3000) -> Data? {
        let box = page.getBoxRect(.cropBox)
        let sideways = page.rotationAngle % 180 != 0
        let size = sideways ? CGSize(width: box.height, height: box.width) : box.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = longest / max(size.width, size.height)
        let whole = CGRect(x: 0, y: 0, width: max((size.width * scale).rounded(), 1),
                           height: max((size.height * scale).rounded(), 1))
        guard let context = CGContext(
            data: nil, width: Int(whole.width), height: Int(whole.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(whole)
        context.interpolationQuality = .high
        context.scaleBy(x: scale, y: scale)
        // Turns the page the way it is meant to be read. It never enlarges,
        // which is why the scale is set above.
        context.concatenate(page.getDrawingTransform(
            .cropBox, rect: CGRect(origin: .zero, size: size), rotate: 0, preserveAspectRatio: true))
        context.drawPDFPage(page)
        return context.makeImage().flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: 0.9) }
    }

    /// Some apps hand over a copy instead of the file itself. It is not kept.
    private static func removeCopy(_ url: URL) {
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        let home = URL(fileURLWithPath: NSHomeDirectory()).resolvingSymlinksInPath().path
        guard path.hasPrefix(home), path.contains("Inbox/") else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// For a file dropped on the window.
    static func dropped(_ items: [NSItemProvider], then open: @escaping @MainActor (Incoming?) -> Void) -> Bool {
        for type in [UTType.pdf, .image] {
            guard let item = items.first(where: { $0.hasItemConformingToTypeIdentifier(type.identifier) }) else { continue }
            _ = item.loadDataRepresentation(for: type) { data, _ in
                let file = data.flatMap { Incoming($0) }
                Task { @MainActor in open(file) }
            }
            return true
        }
        return false
    }
}
