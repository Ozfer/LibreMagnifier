import AVFoundation
import Speech

/// Listens for the names of the app's own buttons.
///
/// Uses only the kind of recognition that has no server behind it, which is why
/// iOS 26 is needed and why there is no notice about speech going to Apple.
/// Nothing has to be said first: it is turned on with a button, and an orange
/// dot from the system shows while the microphone is in use.
@MainActor
final class VoiceCommands: ObservableObject {
    @Published private(set) var isListening = false
    /// The first time, the system may have to fetch the language.
    @Published private(set) var isPreparing = false
    var perform: (KeyboardActions.Action) -> Void = { _ in }
    /// While the app is talking it hears itself, so only Pause is obeyed then.
    var isTalking: () -> Bool = { false }

    private let engine = AVAudioEngine()
    private var listener: AnyObject?
    private var watcher: NSObjectProtocol?

    static var isPossible: Bool {
        if #available(iOS 26, macCatalyst 26, *) { return true }
        return false
    }

    /// - Returns: what went wrong, to be shown, or nil.
    func start() async -> String? {
        guard !isListening, !isPreparing, #available(iOS 26, macCatalyst 26, *) else { return nil }
        isPreparing = true
        defer { isPreparing = false }
        let locales = Self.locales(for: AppLanguage.shared.current, supported: Set(await DictationTranscriber.supportedLocales))
        guard let locale = locales.first else { return "Not available in this language" }
        guard await AVAudioApplication.requestRecordPermission() else { return "Microphone access is off" }
        let spaced = Self.usesSpaces(AppLanguage.shared.current), phrases = Self.phrases
        guard let listener = await Listener(locale: locale, phrases: phrases.map(\.text), heard: { [weak self] text in
            guard let self, let action = Self.match(text, in: phrases, spaced: spaced) else { return false }
            if !self.isTalking() || action == .pause { self.perform(action) }
            return true
        }) else { return "Something went wrong" }
        self.listener = listener
        guard startEngine() else { stop(); return "Something went wrong" }
        isListening = true
        return nil
    }

    func stop() {
        isListening = false
        if #available(iOS 26, macCatalyst 26, *) { (listener as? Listener)?.stop() }
        listener = nil
        if let watcher { NotificationCenter.default.removeObserver(watcher) }
        watcher = nil
        guard Voice.microphoneInUse else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        Voice.microphoneInUse = false
        Voice.prepareAudio()
    }

    private func startEngine() -> Bool {
        guard #available(iOS 26, macCatalyst 26, *), let listener = listener as? Listener else { return false }
        Voice.microphoneInUse = true
        Voice.prepareAudio()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0, let feed = listener.feed(from: format) else { return false }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { buffer, _ in feed.append(buffer) }
        engine.prepare()
        guard (try? engine.start()) != nil else { return false }
        // Headphones coming or going stop the engine.
        if watcher == nil {
            watcher = NotificationCenter.default.addObserver(
                forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.isListening else { return }
                    if !self.startEngine() { self.stop() }
                }
            }
        }
        return true
    }

    // MARK: - Understanding

    /// What each button is called in the app's language. In English, also
    /// other things people say.
    static var phrases: [(text: String, action: KeyboardActions.Action)] {
        let named: [(String, KeyboardActions.Action)] = [
            ("Freeze", .hold), ("Resume", .release), ("Zoom in", .zoomIn), ("Zoom out", .zoomOut),
            ("Light", .light), ("Filters", .filter), ("Read", .read), ("Read aloud", .read), ("Find", .find),
            ("Rotate", .rotate), ("Save", .save), ("Settings", .settings), ("Pause", .pause),
            ("Next", .next), ("Previous", .previous), ("Done", .done), ("Close", .done),
        ]
        var all = named.map { (text: L($0.0), action: $0.1) }
        if AppLanguage.shared.isEnglish {
            let more: [(String, KeyboardActions.Action)] = [
                    ("bigger", .zoomIn), ("closer", .zoomIn), ("smaller", .zoomOut), ("flashlight", .light),
                    ("torch", .light), ("lights", .light), ("filter", .filter), ("unfreeze", .release),
                    ("hold", .hold), ("stop", .pause), ("quiet", .pause), ("back", .previous)]
            all += more.map { (text: $0.0, action: $0.1) }
        }
        return all
    }

    /// The longest phrase in what was said. Long sentences are talk, not commands.
    nonisolated static func match(
        _ said: String, in phrases: [(text: String, action: KeyboardActions.Action)], spaced: Bool
    ) -> KeyboardActions.Action? {
        let said = words(said)
        var best: (length: Int, action: KeyboardActions.Action)?
        for phrase in phrases {
            let wanted = words(phrase.text)
            guard !wanted.isEmpty else { continue }
            let found: Bool
            if spaced {
                found = said.count <= wanted.count + 3 && said.count >= wanted.count
                    && (0...(said.count - wanted.count)).contains { Array(said[$0..<($0 + wanted.count)]) == wanted }
            } else {
                let all = said.joined(), part = wanted.joined()
                found = all.count <= part.count + 6 && all.contains(part)
            }
            let length = wanted.joined().count
            if found, length > (best?.length ?? 0) { best = (length, phrase.action) }
        }
        return best?.action
    }

    nonisolated private static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .components(separatedBy: CharacterSet.letters.union(.nonBaseCharacters).union(.decimalDigits).inverted)
            .filter { !$0.isEmpty }
    }

    nonisolated static func usesSpaces(_ code: String) -> Bool {
        !["zh", "ja", "th", "km", "my"].contains(String(code.prefix(2)))
    }

    /// The kinds of a language that can be listened for, the likeliest first:
    /// the person's own, the usual one, then any other.
    nonisolated static func locales(for code: String, supported: Set<Locale>, own: Locale = .current) -> [Locale] {
        let wanted = Locale.Language(identifier: Locale.Language(identifier: code).maximalIdentifier)
        func rank(_ l: Locale) -> Int { l.region == own.region ? 0 : l.region == wanted.region ? 1 : 2 }
        return supported.filter {
            let language = Locale.Language(identifier: $0.language.maximalIdentifier)
            return language.languageCode == wanted.languageCode && language.script == wanted.script
        }
        .sorted { (rank($0), $0.identifier) < (rank($1), $1.identifier) }
    }
}

/// Turns sound into short pieces of text, entirely on the device.
@available(iOS 26, macCatalyst 26, macOS 26, *)
@MainActor
final class Listener {
    /// Hands sound over from the audio thread, in the form that is wanted.
    final class Feed: @unchecked Sendable {
        private let converter: AVAudioConverter
        private let output: AsyncStream<AnalyzerInput>.Continuation

        fileprivate init?(from: AVAudioFormat, to: AVAudioFormat, output: AsyncStream<AnalyzerInput>.Continuation) {
            guard let converter = AVAudioConverter(from: from, to: to) else { return nil }
            self.converter = converter
            self.output = output
        }

        func append(_ buffer: AVAudioPCMBuffer) {
            let to = converter.outputFormat
            let size = AVAudioFrameCount(Double(buffer.frameLength) * to.sampleRate / buffer.format.sampleRate) + 32
            guard let new = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: size) else { return }
            var given = false
            converter.convert(to: new, error: nil) { _, status in
                status.pointee = given ? .noDataNow : .haveData
                defer { given = true }
                return given ? nil : buffer
            }
            if new.frameLength > 0 { output.yield(AnalyzerInput(buffer: new)) }
        }
    }

    private let analyzer: SpeechAnalyzer
    private let format: AVAudioFormat
    private let input: AsyncStream<AnalyzerInput>.Continuation
    private let heard: (String) -> Bool
    private var reading: Task<Void, Never>?
    private var pause: Task<Void, Never>?
    /// Everything said up to here has been dealt with.
    private var done = CMTime.zero

    /// - Parameter heard: is given what was said after each short silence, and
    ///   answers whether it was a command.
    init?(locale: Locale, phrases: [String], heard: @escaping (String) -> Bool) async {
        let transcriber = DictationTranscriber(
            locale: locale, contentHints: [.shortForm], transcriptionOptions: [],
            reportingOptions: [.volatileResults, .frequentFinalization], attributeOptions: [])
        do {
            if let missing = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                try await missing.downloadAndInstall()
            }
        } catch { return nil }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else { return nil }
        let (stream, input) = AsyncStream.makeStream(of: AnalyzerInput.self)
        self.format = format
        self.input = input
        self.heard = heard
        analyzer = SpeechAnalyzer(modules: [transcriber])
        let context = AnalysisContext()
        context.contextualStrings[.general] = phrases
        try? await analyzer.setContext(context)
        reading = Task { [weak self] in
            do {
                for try await result in transcriber.results { self?.got(result.text, upTo: result.range) }
            } catch {}
        }
        do { try await analyzer.start(inputSequence: stream) } catch { stop(); return nil }
    }

    func feed(from: AVAudioFormat) -> Feed? { Feed(from: from, to: format, output: input) }

    func stop() {
        pause?.cancel()
        reading?.cancel()
        input.finish()
        let analyzer = analyzer
        Task { await analyzer.cancelAndFinishNow() }
    }

    private func got(_ text: AttributedString, upTo range: CMTimeRange) {
        let text = String(text.characters)
        guard range.start >= done, !text.isEmpty else { return }
        pause?.cancel()
        // Waits for a short silence: "find" may be the start of a sentence.
        pause = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, let self else { return }
            _ = self.heard(text)
            // What follows is a new thing said, not more of this one.
            self.done = range.end
            try? await self.analyzer.finalize(through: range.end)
        }
    }
}
