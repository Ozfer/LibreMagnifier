import SwiftUI

/// Switches for features that not everyone needs. Each adds a button to the
/// main screen.
struct ExtraFeatures: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var places: PlaceFinder

    var body: some View {
        Form {
            Section {
                Text("These can get things wrong.")
            }

            Section {
                Toggle(isOn: $settings.roundLabels) { Label("Round label", systemImage: "cylinder.split.1x2") }
            } footer: {
                Text("Turn the bottle or can slowly one full turn, then press “Done”.")
            }

            Section {
                Toggle(isOn: $settings.findDates) { Label("Expiry date", systemImage: "calendar") }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Finds the date on a package and shows it large.")
                    Text("Always check the date on the package itself.")
                }
            }

            Section {
                Toggle(isOn: $settings.findPlace) { Label("Find my place", systemImage: "bookmark") }
                if !places.places.isEmpty {
                    Button("Clear saved places", role: .destructive) { places.forgetAll() }
                }
            } footer: {
                Text("Tap the line where you stop reading, and it is outlined when you point the camera at that page again.")
            }

            Section {
                Toggle(isOn: $settings.pointAtWords) { Label("Point at words", systemImage: "hand.point.up.left") }
            } footer: {
                Text("Point a finger just below a word or button, and it is read aloud.")
            }

            Section {
                Toggle(isOn: $settings.readTables) { Label("Read table", systemImage: "tablecells") }
            } footer: {
                Text("Reads a table, bill or price list row by row.")
            }

            Section {
                Toggle(isOn: $settings.readCodes) { Label("QR codes", systemImage: "qrcode") }
            } footer: {
                Text("Shows what a QR code or barcode says before you open it.")
            }

            if VoiceCommands.isPossible {
                Section {
                    Toggle(isOn: $settings.voiceCommands) { Label("Voice commands", systemImage: "mic") }
                } footer: {
                    Text(L("Tap the microphone, then say the name of a button, such as “%1$@” or “%2$@”. What you say stays on this device.", L("Zoom in"), L("Freeze")))
                }
            }
        }
        .navigationTitle(L("Extra features"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
