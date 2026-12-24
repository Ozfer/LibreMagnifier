import SwiftUI

/// Lays controls out in centred rows, wrapping when a row is full, so no
/// control is ever off screen however large the buttons are set.
struct CentredFlow: Layout {
    var spacing: CGFloat = 10

    private func rows(_ width: CGFloat, _ subviews: Subviews) -> [(items: [Int], size: CGSize)] {
        var result: [(items: [Int], size: CGSize)] = []
        for i in subviews.indices {
            let s = subviews[i].sizeThatFits(.unspecified)
            if var last = result.last, last.size.width + spacing + s.width <= width {
                last.items.append(i)
                last.size.width += spacing + s.width
                last.size.height = max(last.size.height, s.height)
                result[result.count - 1] = last
            } else {
                result.append(([i], s))
            }
        }
        return result
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let r = rows(proposal.width ?? .infinity, subviews)
        let height = r.map(\.size.height).reduce(0, +) + spacing * CGFloat(max(0, r.count - 1))
        let widest = r.map(\.size.width).max() ?? 0
        return CGSize(width: min(widest, proposal.width ?? widest), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(bounds.width, subviews) {
            var x = bounds.midX - row.size.width / 2
            for i in row.items {
                let s = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y + (row.size.height - s.height) / 2),
                                  proposal: ProposedViewSize(s))
                x += s.width + spacing
            }
            y += row.size.height + spacing
        }
    }
}
