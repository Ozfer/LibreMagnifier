import AVFoundation
import NaturalLanguage

/// How everything the app says is spoken.
enum Voice {
    /// Set while the microphone is on, which needs another kind of audio session.
    @MainActor static var microphoneInUse = false

    /// Mixing with others means the magnifier does not silence music or a call.
    @MainActor static func prepareAudio() {
        let session = AVAudioSession.sharedInstance()
        if microphoneInUse {
            try? session.setCategory(.playAndRecord, options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP])
        } else {
            try? session.setCategory(.playback, options: [.mixWithOthers])
        }
        try? session.setActive(true)
    }

    /// - Parameter rate: 0...1, mapped onto the system's own slowest and fastest.
    static func utterance(_ text: String, language whole: String? = nil, rate: Double) -> AVSpeechUtterance {
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = AVSpeechUtteranceMinimumSpeechRate
            + Float(rate) * (AVSpeechUtteranceMaximumSpeechRate - AVSpeechUtteranceMinimumSpeechRate)
        utterance.prefersAssistiveTechnologySettings = true
        // Read each language in a voice that speaks it.
        let language = NLLanguageRecognizer.dominantLanguage(for: whole ?? text)?.rawValue
        if let mine = personal(for: language) {
            utterance.voice = mine
            // Otherwise VoiceOver's own voice takes its place.
            utterance.prefersAssistiveTechnologySettings = false
        } else if let language, !same(language, AVSpeechSynthesisVoice.currentLanguageCode()),
                  let voice = AVSpeechSynthesisVoice(language: language) {
            utterance.voice = voice
        }
        return utterance
    }

    // MARK: - Personal Voice

    /// A voice people make of themselves in the device's own Settings.
    static let personalKey = "personalVoice"

    static var personalVoices: [AVSpeechSynthesisVoice] {
        guard AVSpeechSynthesizer.personalVoiceAuthorizationStatus == .authorized else { return [] }
        return AVSpeechSynthesisVoice.speechVoices().filter { $0.voiceTraits.contains(.isPersonalVoice) }
    }

    private static func personal(for language: String?) -> AVSpeechSynthesisVoice? {
        guard UserDefaults.standard.bool(forKey: personalKey) else { return nil }
        // It speaks only the language it was made in.
        return personalVoices.first { language == nil || same($0.language, language ?? "") }
    }

    /// Whether two codes, such as "zh-Hans" and "zh-CN", are for one language.
    /// Whole codes are compared, since "fi" is Finnish but "fil" is Filipino.
    private static func same(_ a: String, _ b: String) -> Bool {
        a.prefix { $0 != "-" } == b.prefix { $0 != "-" }
    }
}
