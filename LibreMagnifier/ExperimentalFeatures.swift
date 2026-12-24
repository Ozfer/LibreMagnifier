import SwiftUI

/// Switches for features that are not finished. Each adds a button to the
/// main screen.
struct ExperimentalFeatures: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var places: PlaceFinder

    var body: some View {
        Form {
            Section {
                Text("These are still being tested and can get things wrong.")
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
        }
        .navigationTitle(L("Experimental features"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
