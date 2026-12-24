import AVFoundation
import CoreImage
import Vision

/// Decides which of the lines in view have not been said yet.
struct LiveText {
    private var said: [(text: String, seen: Date)] = []
    private var last: [String] = []

    /// The new lines in this look. A line has to be there twice in a row, since
    /// print is misread while the camera is moving.
    mutating func new(in lines: [TextLine], at now: Date = .now) -> [TextLine] {
        let texts = lines.map(\.text)
        defer { last = texts }
        // Coming back to something after a while means wanting to hear it again.
        said.removeAll { now.timeIntervalSince($0.seen) > 10 }
        return lines.filter { line in
            if let i = said.firstIndex(where: { Self.same($0.text, line.text) }) {
                said[i].seen = now
                return false
            }
            return SavedPlace.plain(line.text).count > 1 && last.contains { Self.same($0, line.text) }
        }
    }

    mutating func markSaid(_ lines: [TextLine], at now: Date = .now) {
        said += lines.map { ($0.text, now) }
    }

    /// Alike apart from a misread letter. Numbers have to match: Gate 12 is not
    /// Gate 13.
    static func same(_ a: String, _ b: String) -> Bool {
        let a = SavedPlace.plain(a), b = SavedPlace.plain(b)
        return a.filter(\.isNumber) == b.filter(\.isNumber) && (a == b || SavedPlace.likeness(a, b) > 0.75)
    }
}

/// Finds the print a finger is pointing at.
enum Pointing {
    struct Found: Equatable { var text: String; var box: CGRect }

    /// - Returns: nil when there is no finger, or nothing by it.
    static func look(at image: CIImage) async -> Found? {
        await Task.detached(priority: .userInitiated) { () -> Found? in
            let handler = VNImageRequestHandler(ciImage: image)
            let hand = VNDetectHumanHandPoseRequest()
            hand.maximumHandCount = 1
            try? handler.perform([hand])
            guard let seen = try? hand.results?.first?.recognizedPoint(.indexTip), seen.confidence > 0.3
            else { return nil }
            let tip = CGPoint(x: seen.location.x, y: 1 - seen.location.y)

            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.automaticallyDetectsLanguage = true
            try? handler.perform([request])
            let lines = request.results ?? []
            let boxes = lines.map { flipped($0.boundingBox) }
            guard let i = nearest(boxes, to: tip), let text = lines[i].topCandidates(1).first else { return nil }

            var words: [Found] = []
            text.string.enumerateSubstrings(in: text.string.startIndex..., options: .byWords) { word, range, _, _ in
                if let word, let box = try? text.boundingBox(for: range)?.boundingBox {
                    words.append(Found(text: word, box: flipped(box)))
                }
            }
            return pick(from: words, tip: tip) ?? Found(text: text.string, box: boxes[i])
        }.value
    }

    private static func flipped(_ b: CGRect) -> CGRect {
        CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height)
    }

    /// The line just above the fingertip, which hides what is below it.
    static func nearest(_ boxes: [CGRect], to tip: CGPoint) -> Int? {
        boxes.indices.filter {
            let b = boxes[$0], gap = tip.y - b.maxY
            return tip.x > b.minX - 0.03 && tip.x < b.maxX + 0.03
                && gap > -b.height && gap < max(b.height * 2.5, 0.06)
        }
        .min { abs(tip.y - boxes[$0].maxY) < abs(tip.y - boxes[$1].maxY) }
    }

    /// One word of a long line. A short one is a label or a button, and is
    /// read whole.
    static func pick(from words: [Found], tip: CGPoint) -> Found? {
        guard words.count > 3 else { return nil }
        func distance(_ b: CGRect) -> CGFloat { max(b.minX - tip.x, tip.x - b.maxX, 0) }
        return words.min { distance($0.box) < distance($1.box) }
    }
}

/// Speaks what the live camera sees, without a picture being frozen first.
@MainActor
final class LiveReader: NSObject, ObservableObject {
    /// The word being pointed at, 0...1 from the picture's top left.
    @Published private(set) var pointed: CGRect?
    /// The first time after installing, text recognition takes a while to get ready.
    @Published private(set) var isPreparing = false
    var rate = 0.46

    private let synthesiser = AVSpeechSynthesizer()
    private var live = LiveText()
    private var speaking: [TextLine] = []
    private var missed = 0
    private var lastPointed: String?
    private var candidate: String?
    private var ready = false

    var isSpeaking: Bool { synthesiser.isSpeaking }

    func read(_ image: CIImage) async {
        let lines = await prepared { await TextLine.read(image) }
        guard !Task.isCancelled else { return }
        let new = live.new(in: lines)
        if isSpeaking {
            // Pointed somewhere else since: what is there now matters more.
            let gone = !lines.isEmpty && !speaking.contains { s in lines.contains { LiveText.same($0.text, s.text) } }
            missed = gone ? missed + 1 : 0
            if missed >= 3 { quiet() }
            return
        }
        guard !new.isEmpty else { return }
        live.markSaid(new)
        speaking = new
        missed = 0
        say(TextReader.join(new, aspect: image.extent.width / max(image.extent.height, 1)))
    }

    /// - Returns: true when a new word was found.
    func point(_ image: CIImage) async -> Bool {
        let found = await prepared { await Pointing.look(at: image) }
        guard !Task.isCancelled else { return false }
        pointed = found?.box
        guard let found else { candidate = nil; lastPointed = nil; return false }
        // The finger has to rest on it, not pass over it.
        let rested = candidate.map { LiveText.same($0, found.text) } ?? false
        candidate = found.text
        guard rested, !(lastPointed.map { LiveText.same($0, found.text) } ?? false) else { return false }
        lastPointed = found.text
        quiet()
        say(found.text)
        return true
    }

    func quiet() { synthesiser.stopSpeaking(at: .immediate) }

    func stop() {
        quiet()
        live = LiveText()
        pointed = nil
        lastPointed = nil
        candidate = nil
    }

    private func say(_ text: String) {
        Voice.prepareAudio()
        synthesiser.speak(Voice.utterance(text, rate: rate))
    }

    private func prepared<T>(_ work: () async -> T) async -> T {
        guard !ready else { return await work() }
        let notice = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { self?.isPreparing = true }
        }
        let result = await work()
        notice.cancel()
        isPreparing = false
        ready = true
        return result
    }
}
