import AVFoundation
import SwiftUI

/// Reads in the voice people have made of themselves, where the device can.
struct PersonalVoiceToggle: View {
    @Binding var isOn: Bool
    @State private var none = false

    var body: some View {
        if AVSpeechSynthesizer.personalVoiceAuthorizationStatus != .unsupported {
            VStack(alignment: .leading, spacing: 6) {
                Toggle(isOn: Binding(get: { isOn }, set: turn)) { Label("Personal Voice", systemImage: "person.wave.2") }
                if none {
                    Text("First make one in the device\u{2019}s Settings, under Accessibility, and let apps use it.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func turn(_ on: Bool) {
        isOn = on
        none = false
        guard on else { return }
        AVSpeechSynthesizer.requestPersonalVoiceAuthorization { _ in
            Task { @MainActor in
                none = Voice.personalVoices.isEmpty
                if none { isOn = false }
            }
        }
    }
}
