import CoreImage
import SwiftUI

/// Looks for an expiry date in the picture, live or frozen.
@MainActor
final class DateFinder: ObservableObject {
    @Published private(set) var found: ExpiryDates.Found?
    /// The line it is on, as a 0...1 rectangle from the picture's top left.
    @Published private(set) var box: CGRect?
    /// Where the banner goes, so that it does not cover the date itself.
    @Published private(set) var showAtTop = false

    private var candidate: ExpiryDates.Found?
    private var lastSeen = Date.distantPast

    /// One pass. Returns true when a date has just been found.
    func search(_ image: CIImage) async -> Bool {
        let lines = await TextLine.read(image)
        guard !Task.isCancelled else { return false }
        guard let seen = ExpiryDates.best(in: lines.map(\.text)) else {
            // Kept for a moment against a shaky hand, but not for long, or the
            // date of one package would be shown over the next.
            box = nil
            if Date.now.timeIntervalSince(lastSeen) > 2 { found = nil; candidate = nil }
            return false
        }
        // Believed once it has been read the same way twice.
        let same = { (a: ExpiryDates.Found?) in
            a?.year == seen.year && a?.month == seen.month && a?.day == seen.day && a?.ambiguous == seen.ambiguous
        }
        guard same(candidate) else {
            candidate = seen
            if !same(found) { found = nil; box = nil }
            return false
        }
        lastSeen = .now
        box = lines[seen.line].box
        guard !same(found) else { return false }
        showAtTop = lines[seen.line].box.midY > 0.45
        found = seen
        return true
    }

    func stop() { found = nil; box = nil; candidate = nil }
}

struct DateBanner: View {
    let found: ExpiryDates.Found?

    var body: some View {
        VStack(spacing: 6) {
            if let found {
                Text(verbatim: found.text(locale: AppLanguage.shared.locale))
                    .font(.system(size: 54, weight: .heavy, design: .rounded))
                    .minimumScaleFactor(0.5)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.yellow)
                Text("Always check the date on the package itself.")
                    .font(.system(size: 15))
                    .multilineTextAlignment(.center)
            } else {
                Text("Looking for a date").font(.system(size: 18, weight: .semibold))
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.22), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}
