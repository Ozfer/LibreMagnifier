import SwiftUI

/// The name of a feature beside the icon its button has on the main screen,
/// drawn the same way, so that one can be found from the other.
struct FeatureLabel: View {
    let name: LocalizedStringKey
    let symbols: [String]
    var detail: Text?

    init(_ name: LocalizedStringKey, _ symbols: String..., detail: Text? = nil) {
        self.name = name
        self.symbols = symbols
        self.detail = detail
    }

    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let layout = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            HStack(spacing: 4) {
                ForEach(symbols, id: \.self) { Image(systemName: $0) }
            }
            .font(.system(size: symbols.count > 1 ? 12 : 16, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 40, height: 40)
            .background(Color(white: 0.17), in: Circle())
            .overlay(Circle().stroke(.white.opacity(0.22), lineWidth: 1))
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(name)
                if let detail { detail.font(.footnote).foregroundStyle(.secondary) }
            }
        }
    }
}

/// Switches for the buttons on the main screen: first the usual ones, then
/// those that not everyone needs, which start switched off.
struct FeatureSwitches: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var places: PlaceFinder

    var body: some View {
        Section("Show these controls") {
            Toggle(isOn: $settings.showTorch) { FeatureLabel("Light", "flashlight.on.fill") }
            Toggle(isOn: $settings.showZoomSteps) { FeatureLabel("\(L("Zoom")) + −", "minus", "plus") }
            Toggle(isOn: $settings.showPresets) { FeatureLabel("\(L("Zoom")) 1× 2× 5×", "1.magnifyingglass") }
            Toggle(isOn: $settings.showFlip) { FeatureLabel("Switch camera", Self.flip) }
            Toggle(isOn: $settings.showFocusLock) { FeatureLabel("Lock", "lock.fill") }
        }

        Section {
            Toggle(isOn: $settings.readCodes) {
                FeatureLabel("QR codes", "qrcode.viewfinder",
                             detail: Text("Shows what a QR code or barcode says before you open it."))
            }
            Toggle(isOn: $settings.pointAtWords) {
                FeatureLabel("Point at words", "hand.point.up.left.fill",
                             detail: Text("Point a finger just below a word or button, and it is read aloud."))
            }
            if VoiceCommands.isPossible {
                Toggle(isOn: $settings.voiceCommands) {
                    FeatureLabel("Voice commands", "mic.fill", detail: Text(L(
                        "Tap the microphone, then say the name of a button, such as “%1$@” or “%2$@”. What you say stays on this device.",
                        L("Zoom in"), L("Freeze"))))
                }
            }
            Toggle(isOn: $settings.findDates) {
                FeatureLabel("Expiry date", "calendar", detail:
                    Text("Finds the date on a package and shows it large.") + Text(verbatim: " ")
                    + Text("Always check the date on the package itself."))
            }
            Toggle(isOn: $settings.findPlace) {
                FeatureLabel("Find my place", "bookmark.fill", detail:
                    Text("Tap the line where you stop reading, and it is outlined when you point the camera at that page again."))
            }
            if !places.places.isEmpty {
                Button("Clear saved places", role: .destructive) { places.forgetAll() }
            }
            Toggle(isOn: $settings.guideButton) { FeatureLabel("Reading guide", "ruler.fill") }
            if settings.guideButton {
                LabeledContent {
                    Slider(value: $settings.guideGap, in: 20...300)
                        .sliderWidth()
                        .accessibilityLabel(L("Distance"))
                } label: { Label("Distance", systemImage: "arrow.up.and.down") }
            }
            Toggle(isOn: $settings.readTables) {
                FeatureLabel("Read table", "tablecells", detail: Text("Reads a table, bill or price list row by row."))
            }
            Toggle(isOn: $settings.roundLabels) {
                FeatureLabel("Round label", "cylinder.split.1x2.fill",
                             detail: Text("Turn the bottle or can slowly one full turn, then press “Done”."))
            }
        } header: {
            Text("Extra features")
        } footer: {
            Text("These can get things wrong.")
        }
    }

    private static var flip: String {
        #if targetEnvironment(macCatalyst)
        "camera.fill"
        #else
        "camera.rotate.fill"
        #endif
    }
}
