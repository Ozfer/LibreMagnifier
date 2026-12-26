import CoreImage
import SwiftUI
import Vision

/// What a QR code or barcode says, shown before anything is opened.
struct ReadCode: Equatable {
    var text: String
    var box: CGRect

    /// Only kinds that are safe to offer: a web page, a call, a message.
    var link: URL? {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased() else { return nil }
        if ["http", "https"].contains(scheme) { return url.host()?.isEmpty == false ? url : nil }
        return ["tel", "mailto", "sms"].contains(scheme) ? url : nil
    }

    /// The site itself, which is what tells a real address from a fake one:
    /// in http://bank.com@other.net it is other.net.
    var site: String? {
        guard let link, ["http", "https"].contains(link.scheme?.lowercased()) else { return nil }
        return link.host()
    }
}

@MainActor
final class CodeReader: ObservableObject {
    @Published private(set) var found: ReadCode?
    /// Where it is in the picture now, or nil when it has gone out of view.
    @Published private(set) var box: CGRect?
    private var lastSeen = Date.distantPast
    /// Closed by hand, and not shown again while it stays in view.
    private var closed: String?

    /// - Returns: true when another code was found.
    func search(_ image: CIImage) async -> Bool {
        let new = await Self.look(at: image)
        guard !Task.isCancelled else { return false }
        if box != new?.box { box = new?.box }
        guard let new else {
            // Long enough to put the phone down and press Open.
            if Date.now.timeIntervalSince(lastSeen) > 10 { found = nil }
            if Date.now.timeIntervalSince(lastSeen) > 2 { closed = nil }
            return false
        }
        lastSeen = .now
        guard new.text != found?.text, new.text != closed else { return false }
        closed = nil
        found = new
        return true
    }

    func close() { closed = found?.text; found = nil }

    func stop() { found = nil; box = nil; closed = nil }

    /// The code nearest the middle.
    nonisolated static func look(at image: CIImage) async -> ReadCode? {
        await Task.detached(priority: .userInitiated) { () -> ReadCode? in
            let request = VNDetectBarcodesRequest()
            #if targetEnvironment(simulator)
            // The newer ones do not run in the Simulator.
            request.revision = VNDetectBarcodesRequestRevision1
            #endif
            try? VNImageRequestHandler(ciImage: image).perform([request])
            let all = (request.results ?? []).compactMap { seen -> ReadCode? in
                guard let text = seen.payloadStringValue, !text.isEmpty else { return nil }
                let b = seen.boundingBox
                return ReadCode(text: text, box: CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height))
            }
            func distance(_ c: ReadCode) -> CGFloat { hypot(c.box.midX - 0.5, c.box.midY - 0.5) }
            return all.min { distance($0) < distance($1) }
        }.value
    }
}

struct CodeCard: View {
    let found: ReadCode
    let speak: (String) -> Void
    let close: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 10) {
            if let site = found.site {
                Text(verbatim: site)
                    .scaledFont(28, .heavy)
                    .foregroundStyle(.yellow)
                    .lineLimit(2).minimumScaleFactor(0.5)
                    .padding(.horizontal, 36)
            }
            Text(verbatim: found.text)
                .scaledFont(found.site == nil ? 24 : 15, .semibold)
                .lineLimit(4)
                .padding(.horizontal, found.site == nil ? 36 : 0)
            HStack(spacing: 10) {
                cardButton("Read aloud", "speaker.wave.2.fill", Color(white: 0.3)) { speak(found.site ?? found.text) }
                if let link = found.link {
                    cardButton("Open", "arrow.up.right.square.fill", .accentColor) { openURL(link) }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
        .foregroundStyle(.white)
        .padding(16)
        .background(.black.opacity(0.88), in: RoundedRectangle(cornerRadius: 18))
        .overlay(alignment: .topTrailing) {
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 18, weight: .bold)).frame(width: 50, height: 50)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .accessibilityLabel(L("Close"))
        }
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.22), lineWidth: 1))
    }

    private func cardButton(_ name: String, _ symbol: String, _ colour: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(L(name), systemImage: symbol)
                .scaledFont(18, .bold)
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, minHeight: 50)
                .padding(.horizontal, 6)
                .foregroundStyle(colour == .accentColor ? .black : .white)
                .background(colour, in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}
