import SwiftUI
#if canImport(Translation) && !targetEnvironment(macCatalyst)
import Translation
#endif

/// The recognised text as large type — the other half of Read Aloud, for
/// people who would rather read it big than hear it.
struct LargeTextSheet: View {
    @ObservedObject var reader: TextReader
    @ObservedObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    @State private var showTranslation = false
    @State private var links: [FoundLink] = []
    @Environment(\.openURL) private var openURL
    @AppStorage("readerSize")   private var size: Double = 34
    @Environment(\.verticalSizeClass) private var heightClass
    @AppStorage("readerScheme") private var schemeRaw: String = ReaderScheme.system.rawValue

    private var scheme: ReaderScheme {
        get { ReaderScheme(rawValue: schemeRaw) ?? .system }
        nonmutating set { schemeRaw = newValue.rawValue }
    }

    var body: some View {
        NavigationStack {
            ReadingText(text: reader.recognisedText, word: reader.word, size: size, scheme: scheme)
                .background(scheme.background)
                .background(ArrowKeys(keys: [
                    UIKeyCommand.inputLeftArrow: { reader.skip(forward: false) },
                    UIKeyCommand.inputRightArrow: { reader.skip(forward: true) },
                ]).accessibilityHidden(true))
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    if !links.isEmpty { linkRow }
                    if heightClass == .compact {
                        // Sideways, two short rows leave room for the text.
                        if !settings.simpleMode {
                            HStack(spacing: 20) { sizeRow; speedRow }
                        }
                        HStack(spacing: 16) {
                            if settings.simpleMode { sizeRow } else { colourRow }
                            playRow.frame(maxWidth: 380)
                        }
                    } else {
                        sizeRow
                        if !settings.simpleMode { colourRow; speedRow }
                        playRow
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, heightClass == .compact ? 8 : 0)
                .padding(.bottom, heightClass == .compact ? 2 : 10)
                .background(.bar)
            }
            .onChange(of: reader.recognisedText, initial: true) { _, text in links = FoundLink.all(in: text) }
            .navigationTitle(L("Text"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if TranslationSheet.available, !settings.simpleMode {
                        Button("Translate") { reader.stopSpeaking(); showTranslation = true }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { reader.stopSpeaking(); dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
            }
            .modifier(TranslationSheet(isPresented: $showTranslation, text: reader.recognisedText))
        }
    }

    private var sizeRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "textformat.size.smaller")
            Slider(value: $size, in: 18...96)
                .accessibilityLabel(L("Text size"))
            Image(systemName: "textformat.size.larger")
        }
    }

    private var colourRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ReaderScheme.allCases) { s in
                    Button { scheme = s } label: {
                        Text("Aa")
                            .font(.system(size: 15, weight: .bold))
                            .frame(width: 54, height: 38)
                            .foregroundStyle(s.foreground)
                            .background(s.background, in: RoundedRectangle(cornerRadius: 9))
                            .overlay(
                                RoundedRectangle(cornerRadius: 9)
                                    .stroke(scheme == s ? Color.accentColor : .gray.opacity(0.4),
                                            lineWidth: scheme == s ? 3 : 1))
                            .onTick(scheme == s)
                            .padding(.top, 4)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L(s.label))
                    .accessibilityAddTraits(scheme == s ? .isSelected : [])
                }
            }
        }
    }

    private var speedRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "tortoise.fill").font(.system(size: 13))
            Slider(value: $settings.speechRate, in: 0...1) { moving in
                if !moving { reader.rateChanged(to: settings.speechRate) }
            }
            .accessibilityLabel(L("Speaking speed"))
            Image(systemName: "hare.fill").font(.system(size: 13))
        }
    }

    private var playRow: some View {
        HStack(spacing: 10) {
            skipButton("backward.end.fill", "Previous", forward: false)
                .disabled(!reader.canSkipBack)
            Button {
                reader.rate = settings.speechRate
                reader.togglePause()
                settings.speakAtOnce = reader.isSpeaking
            } label: {
                Label(L(reader.isSpeaking ? "Pause" : reader.word == nil ? "Read aloud" : "Resume"),
                      systemImage: reader.isSpeaking ? "pause.fill" : "speaker.wave.2.fill")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .foregroundStyle(.black)
                    .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 13))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.space, modifiers: [])
            skipButton("forward.end.fill", "Next", forward: true)
                .disabled(!reader.canSkipForward)
        }
    }

    /// Numbers and addresses as buttons, since a link in the text is a small
    /// thing to hit.
    private var linkRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(links) { link in
                    Button {
                        reader.pause()
                        openURL(link.url)
                    } label: {
                        Label(link.text, systemImage: link.symbol)
                            .font(.body.weight(.semibold))
                            .lineLimit(1)
                            .padding(.horizontal, 16)
                            .frame(maxWidth: 320, minHeight: 48)
                            .foregroundStyle(.white)
                            .background(Color(red: 0.08, green: 0.30, blue: 0.72), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// Moves by a sentence.
    private func skipButton(_ symbol: String, _ label: String, forward: Bool) -> some View {
        Button { reader.skip(forward: forward) } label: {
            Image(systemName: symbol)
                .frame(width: 62)
                .padding(.vertical, 14)
                .background(.gray.opacity(0.3), in: RoundedRectangle(cornerRadius: 13))
        }
        .accessibilityLabel(L(label))
    }
}

/// Apple's own translation sheet. iOS does the translating, and may offer to
/// download a language the first time it is used.
private struct TranslationSheet: ViewModifier {
    static var available: Bool {
        #if targetEnvironment(macCatalyst)
        return false
        #else
        if #available(iOS 17.4, *) { return true }
        return false
        #endif
    }

    @Binding var isPresented: Bool
    let text: String

    func body(content: Content) -> some View {
        #if targetEnvironment(macCatalyst)
        content
        #else
        if #available(iOS 17.4, *) {
            content.translationPresentation(isPresented: $isPresented, text: text)
        } else {
            content
        }
        #endif
    }
}

enum ReaderScheme: String, CaseIterable, Identifiable {
    case system, whiteOnBlack, blackOnWhite, yellowOnBlack, blackOnYellow, blueOnCream

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system:        return "Automatic"
        case .whiteOnBlack:  return "White on Black"
        case .blackOnWhite:  return "Black on White"
        case .yellowOnBlack: return "Yellow on Black"
        case .blackOnYellow: return "Black on Yellow"
        case .blueOnCream:   return "Blue"
        }
    }

    var foreground: Color {
        switch self {
        case .system:        return .primary
        case .whiteOnBlack:  return .white
        case .blackOnWhite:  return .black
        case .yellowOnBlack: return Color(red: 1, green: 0.85, blue: 0.15)
        case .blackOnYellow: return .black
        case .blueOnCream:   return Color(red: 0.05, green: 0.15, blue: 0.55)
        }
    }

    var background: Color {
        switch self {
        case .system:        return Color(.systemBackground)
        case .whiteOnBlack:  return .black
        case .blackOnWhite:  return .white
        case .yellowOnBlack: return .black
        case .blackOnYellow: return Color(red: 1, green: 0.88, blue: 0.28)
        case .blueOnCream:   return Color(red: 0.99, green: 0.96, blue: 0.88)
        }
    }
}

/// Text read earlier, kept on the device.
struct HistorySheet: View {
    @ObservedObject var history: ReadingHistory
    @ObservedObject var reader: TextReader
    @ObservedObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(history.entries) { entry in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(entry.text)
                            .font(.body)
                            .lineLimit(4)
                        Text(entry.date, format: .dateTime.day().month().hour().minute())
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                    .onTapGesture {
                        reader.rate = settings.speechRate
                        reader.speakArbitrary(entry.text)
                    }
                }
                .onDelete { history.remove(at: $0) }
            }
            .overlay {
                if history.entries.isEmpty {
                    ContentUnavailableView(L("Nothing read yet"), systemImage: "clock")
                }
            }
            .navigationTitle(L("History"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .destructiveAction) {
                    Button("Clear history", role: .destructive) { history.clear() }
                        .disabled(history.entries.isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { reader.stopSpeaking(); dismiss() }
                }
            }
        }
    }
}

struct SettingsSheet: View {
    /// A new issue on GitHub, with the versions filled in where they can be
    /// seen and removed. Nothing is sent until the person sends it.
    private static let reportURL: URL = {
        let app = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let system = ProcessInfo.processInfo.operatingSystemVersion
        #if targetEnvironment(macCatalyst)
        let name = "macOS"
        #else
        let name = UIDevice.current.systemName
        #endif
        var url = URLComponents(string: "https://github.com/Ozfer/LibreMagnifier/issues/new")!
        url.queryItems = [URLQueryItem(
            name: "body",
            value: "\n\n\nLibreMagnifier \(app), \(name) \(system.majorVersion).\(system.minorVersion)")]
        return url.url!
    }()

    @ObservedObject private var language = AppLanguage.shared
    @ObservedObject var settings: AppSettings
    @ObservedObject var camera: CameraController
    @ObservedObject var history: ReadingHistory
    @ObservedObject var places: PlaceFinder
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink { LanguageList(close: { dismiss() }) } label: {
                        LabeledContent {
                            Text(verbatim: AppLanguage.all.first { $0.code == language.current }?.name ?? "")
                        } label: {
                            Label("Language", systemImage: "globe")
                        }
                    }
                }

                Section {
                    Toggle(isOn: $settings.simpleMode) { Label("Simple mode", systemImage: "square.grid.2x2.fill") }
                } footer: {
                    Text("Only zoom, light, freeze and read, with large buttons.")
                }

                FeatureSwitches(settings: settings, places: places)

                Section("Image") {
                    LabeledContent {
                        Slider(value: $settings.brightness, in: -0.5...0.5).sliderWidth()
                    } label: { Label("Brightness", systemImage: "sun.max") }
                    LabeledContent {
                        Slider(value: $settings.contrast, in: 0.5...3).sliderWidth()
                    } label: { Label("Contrast", systemImage: "circle.lefthalf.filled") }
                    Button("Reset") { settings.resetImage() }
                }

                Section {
                    Toggle(isOn: $settings.keepAwake) { Label("Keep the screen awake", systemImage: "iphone.badge.play") }
                    Picker(selection: Binding(
                        get: { settings.steadyLines ? 2 : settings.stabilise ? 1 : 0 },
                        set: { settings.steadyLines = $0 == 2; settings.stabilise = $0 == 1 })
                    ) {
                        Text("Off").tag(0)
                        Text("On").tag(1)
                        Text("Up and down only").tag(2)
                    } label: { Label("Stabilisation", systemImage: "hand.raised.slash") }
                    if camera.torchAvailable {
                        Toggle(isOn: $settings.autoLight) { Label("Turn the light on in the dark", systemImage: "flashlight.on.fill") }
                    }
                    if camera.supports4K {
                        Toggle(isOn: $settings.highQuality) { Label(String("4K"), systemImage: "4k.tv") }
                    }
                } header: {
                    Text("Camera")
                } footer: {
                    Text("Up and down only: keeps a line of print level as you move along it. 4K: finer detail, but uses more battery.")
                }

                Section {
                    Toggle(isOn: Binding(
                        get: { camera.manualFocus != nil },
                        set: { camera.manualFocus = $0 ? 0.5 : nil })) { Label("Manual focus", systemImage: "scope") }
                    if camera.manualFocus != nil {
                        LabeledContent("Distance") {
                            Slider(value: Binding(
                                get: { camera.manualFocus ?? 0.5 },
                                set: { camera.manualFocus = $0 }), in: 0...1)
                                .sliderWidth()
                        }
                    }
                }

                Section {
                    LabeledContent {
                        Slider(value: $settings.buttonScale, in: 0.85...1.8, step: 0.05)
                            .sliderWidth()
                    } label: { Label("Button size", systemImage: "circle.circle") }
                    Toggle(isOn: $settings.showLabels) { Label("Labels under buttons", systemImage: "textformat") }
                    Toggle(isOn: $settings.colourCoded) { Label("Colour-coded buttons", systemImage: "paintpalette") }
                    Toggle(isOn: $settings.boldControls) { Label("Heavier icons", systemImage: "bold") }
                    #if !targetEnvironment(macCatalyst)
                    if #available(iOS 17.2, *) {
                        Picker(selection: $settings.volumeAction) {
                            ForEach(VolumeAction.allCases) { Text(L($0.label)).tag($0) }
                        } label: { Label("Volume buttons", systemImage: "speaker.wave.2") }
                    }
                    #endif
                    Toggle(isOn: $settings.pinchZoom) { Label("Pinch to magnify", systemImage: "hand.pinch") }
                    Toggle(isOn: $settings.haptics) { Label("Vibrate on tap", systemImage: "iphone.radiowaves.left.and.right") }
                    Toggle(isOn: $settings.shakeControls) { Label("Shake to hide the controls", systemImage: "eye.slash") }
                } header: {
                    Text("Controls")
                } footer: {
                    Text("Make the buttons as large as you need.")
                }

                Section {
                    Toggle(isOn: $settings.settingsLock) { Label("Hold to open settings", systemImage: "gearshape.fill") }
                    if settings.settingsLock {
                        LabeledContent("\(L("Hold time")): \(settings.lockDelay.formatted(.number.precision(.fractionLength(1)))) s") {
                            Slider(value: $settings.lockDelay, in: 0.3...5, step: 0.1)
                                .sliderWidth(150)
                        }
                    }
                } header: {
                    Text("Lock")
                } footer: {
                    Text("Stops a setting being changed by accident.")
                }

                Section {
                    LabeledContent {
                        Slider(value: $settings.speechRate, in: 0...1).sliderWidth()
                    } label: { Label("Speaking speed", systemImage: "speedometer") }
                    PersonalVoiceToggle(isOn: $settings.personalVoice)
                    Toggle(isOn: $settings.keepHistory) { Label("History", systemImage: "clock.arrow.circlepath") }
                    if !history.entries.isEmpty {
                        Button("Clear history", role: .destructive) {
                            history.clear()
                        }
                    }
                } header: {
                    Text("Read aloud")
                } footer: {
                    Text("History is stored on this device only.")
                }

                #if !targetEnvironment(macCatalyst)
                Section {
                    Label("To use a TV, turn on Screen Mirroring in Control Center. It shows only the picture.",
                          systemImage: "tv")
                }
                #endif

                Section {
                    Link(destination: URL(string: "https://github.com/Ozfer/LibreMagnifier")!) {
                        Label(String("\(L("Source code")) (GPL-3.0)"), systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                    Link(destination: URL(string: "https://github.com/Ozfer/LibreMagnifier/blob/main/PRIVACY.md")!) {
                        Label("Privacy policy", systemImage: "hand.raised")
                    }
                    Link(destination: Self.reportURL) {
                        Label("Report a problem", systemImage: "ladybug")
                    }
                } footer: {
                    Text("Free and open source. No ads, no purchases, no tracking. Nothing you magnify leaves your device.")
                }
            }
            .roomyRows()
            .navigationTitle(L("Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
