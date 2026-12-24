import SwiftUI

/// Large, selectable text that marks the word being spoken and keeps it in view.
struct ReadingText: UIViewRepresentable {
    let text: String
    let word: NSRange?
    let size: Double
    let scheme: ReaderScheme

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.textContainerInset = UIEdgeInsets(top: 20, left: 15, bottom: 20, right: 15)
        view.alwaysBounceVertical = true
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        let shown = context.coordinator
        let ink = UIColor(scheme.foreground), paper = UIColor(scheme.background)
        let all = NSRange(location: 0, length: (text as NSString).length)

        if shown.text != text || shown.size != size || shown.scheme != scheme {
            let plain = UIFont.systemFont(ofSize: size, weight: .semibold)
            let font = plain.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? plain
            let shownText = NSMutableAttributedString(string: text, attributes: [.font: font, .foregroundColor: ink])
            for link in FoundLink.all(in: text) {
                shownText.addAttributes([.link: link.url, .underlineStyle: NSUnderlineStyle.thick.rawValue], range: link.range)
            }
            // Only the line under it, so that the marked word keeps its colours.
            view.linkTextAttributes = [:]
            view.attributedText = shownText
            view.backgroundColor = paper
            (shown.text, shown.size, shown.scheme, shown.word) = (text, size, scheme, nil)
        }

        guard shown.word != word else { return }
        let storage = view.textStorage
        storage.beginEditing()
        if let old = shown.word.map({ NSIntersectionRange($0, all) }) {
            storage.removeAttribute(.backgroundColor, range: old)
            storage.addAttribute(.foregroundColor, value: ink, range: old)
        }
        let new = word.map { NSIntersectionRange($0, all) }
        if let new, new.length > 0 {
            // The scheme turned inside out stands out in every scheme.
            storage.addAttributes([.backgroundColor: ink, .foregroundColor: paper], range: new)
        }
        storage.endEditing()
        shown.word = word
        // Never pulls the page away from someone who is moving it.
        if let new, new.length > 0, !view.isDragging, !view.isDecelerating {
            // Shows a little of what comes next, then makes sure of the word.
            view.scrollRangeToVisible(NSIntersectionRange(NSRange(location: new.location, length: 70), all))
            view.scrollRangeToVisible(new)
        }
    }

    func makeCoordinator() -> Shown { Shown() }

    final class Shown {
        var text: String?
        var size = 0.0
        var scheme: ReaderScheme?
        var word: NSRange?
    }
}
