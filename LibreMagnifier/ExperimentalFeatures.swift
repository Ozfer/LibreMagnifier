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
                englishOnly("Turn a bottle or can slowly in front of the camera, and its label is joined into one flat picture to magnify or hear. Press Done after one full turn.").map(Text.init(verbatim:))
            }

            Section {
                Toggle(isOn: $settings.findDates) { Label("Expiry date", systemImage: "calendar") }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    englishOnly("Finds the date on a package and shows it large. A date that could be read two ways, such as 03/04/27, is shown as printed.").map(Text.init(verbatim:))
                    Text("Always check the date on the package itself.")
                }
            }

            Section {
                Toggle(isOn: $settings.findPlace) { Label("Find my place", systemImage: "bookmark") }
                if !places.places.isEmpty {
                    Button("Clear saved places", role: .destructive) { places.forgetAll() }
                }
            } footer: {
                englishOnly("Tap the line where you stop reading. Next time, point the camera at the page and that line is outlined. The words around it are kept on this device only.").map(Text.init(verbatim:))
            }
        }
        .navigationTitle(L("Experimental features"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
