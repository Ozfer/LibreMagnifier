import SwiftUI

/// The recognised text as large, selectable type — the other half of Read Aloud,
/// for people who would rather read it big than hear it.
struct LargeTextSheet: View {
    @ObservedObject var reader: TextReader
    @Environment(\.dismiss) private var dismiss
    @State private var size: Double = 34

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(reader.recognisedText)
                    .font(.system(size: size, weight: .semibold, design: .rounded))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    HStack(spacing: 12) {
                        Image(systemName: "textformat.size.smaller")
                        Slider(value: $size, in: 18...86)
                            .accessibilityLabel("Text size")
                        Image(systemName: "textformat.size.larger")
                    }

                    Button {
                        reader.isSpeaking ? reader.stopSpeaking() : reader.speak()
                    } label: {
                        Label(reader.isSpeaking ? "Stop" : "Read aloud",
                              systemImage: reader.isSpeaking ? "stop.fill" : "speaker.wave.2.fill")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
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
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Image") {
                    LabeledContent("Brightness") {
                        Slider(value: $settings.brightness, in: -0.5...0.5)
                            .frame(width: 180)
                    }
                    LabeledContent("Contrast") {
                        Slider(value: $settings.contrast, in: 0.5...3)
                            .frame(width: 180)
                    }
                    Button("Reset") {
                        settings.brightness = 0
                        settings.contrast = 1
                    }
                }

                Section {
                    Toggle("Stabilisation", isOn: $settings.stabilise)
                    Toggle("Reading guide", isOn: $settings.readingGuide)
                    if camera.supportsHighFrameRate {
                        Toggle("4K and 60 fps", isOn: $settings.highQuality)
                    }
                } header: {
                    Text("Camera")
                } footer: {
                    Text("Stabilisation steadies the image for shaky hands. "
                         + "4K and 60 fps give finer detail and smoother movement, "
                         + "and use more battery.")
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
                                .frame(width: 180)
                        }
                    }
                }

                Section {
                    Link(destination: URL(string: "https://github.com/Ozfer/LibreMagnifier")!) {
                        Label("Source code", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                } footer: {
                    Text("Free and open source, GPL-3.0. No ads, no in-app purchases, "
                         + "no accounts, no analytics, no network access of any kind. "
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
