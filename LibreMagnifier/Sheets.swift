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
    @AppStorage("readerSize")   private var size: Double = 34
    @AppStorage("readerScheme") private var schemeRaw: String = ReaderScheme.system.rawValue

    private var scheme: ReaderScheme {
        get { ReaderScheme(rawValue: schemeRaw) ?? .system }
        nonmutating set { schemeRaw = newValue.rawValue }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(reader.recognisedText)
                    .font(.system(size: size, weight: .semibold, design: .rounded))
                    .foregroundStyle(scheme.foreground)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
            }
            .background(scheme.background)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    HStack(spacing: 12) {
                        Image(systemName: "textformat.size.smaller")
                        Slider(value: $size, in: 18...96)
                            .accessibilityLabel("Text size")
                        Image(systemName: "textformat.size.larger")
                    }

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
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(s.label)
                            }
                        }
                    }

                    HStack(spacing: 10) {
                        Image(systemName: "tortoise.fill").font(.system(size: 13))
                        Slider(value: $settings.speechRate, in: 0...1)
                            .accessibilityLabel("Speaking speed")
                        Image(systemName: "hare.fill").font(.system(size: 13))
                    }

                    Button {
                        reader.rate = settings.speechRate
                        reader.isSpeaking ? reader.stopSpeaking() : reader.speak()
                    } label: {
                        Label(reader.isSpeaking ? "Stop" : "Read aloud",
                              systemImage: reader.isSpeaking ? "stop.fill" : "speaker.wave.2.fill")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .foregroundStyle(.white)
                            .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 13))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 10)
                .background(.bar)
            }
            .navigationTitle("Text")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if TranslationSheet.available {
                        Button("Translate") { reader.stopSpeaking(); showTranslation = true }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { reader.stopSpeaking(); dismiss() }
                }
            }
            .modifier(TranslationSheet(isPresented: $showTranslation, text: reader.recognisedText))
        }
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
        case .system:        return "System"
        case .whiteOnBlack:  return "White on black"
        case .blackOnWhite:  return "Black on white"
        case .yellowOnBlack: return "Yellow on black"
        case .blackOnYellow: return "Black on yellow"
        case .blueOnCream:   return "Blue on cream"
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
                            .font(.system(size: 17))
                            .lineLimit(4)
                        Text(entry.date, format: .dateTime.day().month().hour().minute())
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        reader.rate = settings.speechRate
                        reader.speakArbitrary(entry.text)
                    }
                }
                .onDelete { history.remove(at: $0) }
            }
            .overlay {
                if history.entries.isEmpty {
                    ContentUnavailableView("Nothing read yet", systemImage: "clock")
                }
            }
            .navigationTitle("History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .destructiveAction) {
                    Button("Clear", role: .destructive) { history.clear() }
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
    @ObservedObject var settings: AppSettings
    @ObservedObject var camera: CameraController
    @ObservedObject var history: ReadingHistory
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Image") {
                    LabeledContent("Brightness") {
                        Slider(value: $settings.brightness, in: -0.5...0.5).frame(width: 170)
                    }
                    LabeledContent("Contrast") {
                        Slider(value: $settings.contrast, in: 0.5...3).frame(width: 170)
                    }
                    Button("Reset image adjustments") { settings.resetImage() }
                }

                Section {
                    Toggle("Keep the screen awake", isOn: $settings.keepAwake)
                    Toggle("Stabilisation", isOn: $settings.stabilise)
                    Toggle("Reading guide", isOn: $settings.readingGuide)
                    if camera.torchAvailable {
                        Toggle("Turn the light on in a dark room", isOn: $settings.autoLight)
                    }
                    if camera.supportsHighFrameRate {
                        Toggle("4K and 60 fps", isOn: $settings.highQuality)
                    }
                } header: {
                    Text("Camera")
                } footer: {
                    Text("Keeping the screen awake stops it dimming while you read. "
                         + "Stabilisation steadies the image for shaky hands. "
                         + "4K and 60 fps give finer detail, and use more battery.")
                }

                Section("Manual focus") {
                    Toggle("Use manual focus", isOn: Binding(
                        get: { camera.manualFocus != nil },
                        set: { camera.manualFocus = $0 ? 0.5 : nil }))
                    if camera.manualFocus != nil {
                        LabeledContent("Near — Far") {
                            Slider(value: Binding(
                                get: { camera.manualFocus ?? 0.5 },
                                set: { camera.manualFocus = $0 }), in: 0...1)
                                .frame(width: 170)
                        }
                    }
                }

                Section {
                    LabeledContent("Button size") {
                        Slider(value: $settings.buttonScale, in: 0.85...1.8, step: 0.05)
                            .frame(width: 170)
                    }
                    Toggle("Labels under buttons", isOn: $settings.showLabels)
                    Toggle("Colour-coded buttons", isOn: $settings.colourCoded)
                    Toggle("Heavier icons", isOn: $settings.boldControls)
                    #if !targetEnvironment(macCatalyst)
                    if #available(iOS 17.2, *) {
                        Picker("Volume buttons", selection: $settings.volumeAction) {
                            ForEach(VolumeAction.allCases) { Text($0.label).tag($0) }
                        }
                    }
                    #endif
                    Toggle("Vibrate on tap", isOn: $settings.haptics)
                    Toggle("Shake to hide the controls", isOn: $settings.shakeControls)
                } header: {
                    Text("Controls")
                } footer: {
                    Text("A magnifier is used by people who cannot easily see the "
                         + "magnifier's own buttons. Make them as large as you need.")
                }

                Section("Show these controls") {
                    Toggle("Light", isOn: $settings.showTorch)
                    Toggle("Zoom + and −", isOn: $settings.showZoomSteps)
                    Toggle("Zoom presets", isOn: $settings.showPresets)
                    Toggle("Switch camera", isOn: $settings.showFlip)
                    Toggle("Lock focus", isOn: $settings.showFocusLock)
                }

                Section {
                    Toggle("Hold to open settings", isOn: $settings.settingsLock)
                    if settings.settingsLock {
                        LabeledContent("Hold for \(settings.lockDelay, specifier: "%.1f")s") {
                            Slider(value: $settings.lockDelay, in: 0.3...5, step: 0.1)
                                .frame(width: 150)
                        }
                    }
                } header: {
                    Text("Lock")
                } footer: {
                    Text("Stops a setting being changed by accident while you hold "
                         + "the phone up to something.")
                }

                Section {
                    LabeledContent("Speaking speed") {
                        Slider(value: $settings.speechRate, in: 0...1).frame(width: 170)
                    }
                    Toggle("Keep what was read", isOn: $settings.keepHistory)
                    if !history.entries.isEmpty {
                        Button("Clear history (\(history.entries.count))", role: .destructive) {
                            history.clear()
                        }
                    }
                } header: {
                    Text("Reading aloud")
                } footer: {
                    Text("History is stored on this device only.")
                }

                Section {
                    Link(destination: URL(string: "https://github.com/Ozfer/LibreMagnifier")!) {
                        Label("Source code", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                } footer: {
                    Text("Free and open source, GPL-3.0. No ads, no in-app purchases, "
                         + "no accounts, no analytics, and no networking code. "
                         + "Nothing you magnify leaves your device.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
