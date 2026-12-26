import SwiftUI

/// User settings, persisted so the app opens the way it was left — which
/// matters for anyone who sets it up once for their eyes and never changes it.
@MainActor
final class AppSettings: ObservableObject {
    @AppStorage("filter")        var filterRaw: String = MagnifierFilter.none.rawValue
    @AppStorage("lastFilter")    var lastFilterRaw: String = MagnifierFilter.invert.rawValue
    @AppStorage("brightness")    var brightness: Double = 0
    @AppStorage("contrast")      var contrast: Double = 1
    @AppStorage("filterStrength") var filterStrength: Double = 1
    @AppStorage("steadyLines")   var steadyLines: Bool = false
    @AppStorage("stabilise")     var stabilise: Bool = true
    @AppStorage("highQuality")   var highQuality: Bool = true
    /// Whether the reading guide has a button. `readingGuide` is whether it is on.
    @AppStorage("guideButton")   var guideButton: Bool = false
    @AppStorage("readingGuide")  var readingGuide: Bool = false
    @AppStorage("guideGap")      var guideGap: Double = 86
    @AppStorage("guidePosition") var guidePosition: Double = 0.5
    @AppStorage("showControls")  var showControls: Bool = true

    // Reading aloud
    @AppStorage("speechRate")    var speechRate: Double = 0.46
    /// Whether reading starts by itself. Follows how it was last left, so that
    /// someone who only wants the large text silences it once.
    @AppStorage("speakAtOnce")   var speakAtOnce: Bool = true
    @AppStorage(Voice.personalKey) var personalVoice: Bool = false
    @AppStorage("keepHistory")   var keepHistory: Bool = true

    // Low-vision interface. The point of these is that a magnifier is used by
    // people who cannot easily see the magnifier's own buttons.
    @AppStorage("buttonScale")   var buttonScale: Double = 1.0
    @AppStorage("showLabels")    var showLabels: Bool = false
    @AppStorage("colourCoded")   var colourCoded: Bool = false
    @AppStorage("boldControls")  var boldControls: Bool = false
    @AppStorage("settingsLock")  var settingsLock: Bool = false
    @AppStorage("lockDelay")     var lockDelay: Double = 1.5

    /// Only what most people need, as large as it goes.
    @AppStorage("simpleMode")    var simpleMode: Bool = false

    // Which controls to show at all.
    @AppStorage("showTorch")     var showTorch: Bool = true
    @AppStorage("showZoomSteps") var showZoomSteps: Bool = true
    @AppStorage("showPresets")   var showPresets: Bool = true
    @AppStorage("showFlip")      var showFlip: Bool = true
    @AppStorage("showFocusLock") var showFocusLock: Bool = true

    // Extra features
    @AppStorage("findDates")     var findDates: Bool = false
    @AppStorage("findPlace")     var findPlace: Bool = false
    @AppStorage("roundLabels")   var roundLabels: Bool = false
    @AppStorage("pointAtWords")  var pointAtWords: Bool = false
    @AppStorage("readTables")    var readTables: Bool = false
    @AppStorage("readCodes")     var readCodes: Bool = false
    @AppStorage("voiceCommands") var voiceCommands: Bool = false
    // Whether the buttons of these three were left on. They work side by side.
    @AppStorage("codesOn")       var codesOn: Bool = false
    @AppStorage("pointingOn")    var pointingOn: Bool = false
    @AppStorage("voiceOn")       var voiceOn: Bool = false

    // Behaviour
    @AppStorage("keepAwake")     var keepAwake: Bool = true
    @AppStorage("autoLight")     var autoLight: Bool = false
    @AppStorage("volumeAction")  var volumeAction: VolumeAction = .freeze
    @AppStorage("pinchZoom")     var pinchZoom: Bool = true
    @AppStorage("haptics")       var haptics: Bool = true
    @AppStorage("shakeControls") var shakeControls: Bool = true

    var filter: MagnifierFilter {
        get { MagnifierFilter(rawValue: filterRaw) ?? .none }
        set {
            filterRaw = newValue.rawValue
            if newValue != .none { lastFilterRaw = newValue.rawValue }
        }
    }

    /// Switches between no filter and the last one used.
    func toggleFilter() {
        filter = filter == .none ? (MagnifierFilter(rawValue: lastFilterRaw) ?? .invert) : .none
    }

    /// Control sizes, scaled. 54 points is Apple's comfortable minimum; the
    /// top of the range is deliberately far beyond the usual "large" setting.
    var controlSize: CGFloat { 54 * scale }
    var smallControlSize: CGFloat { 46 * scale }
    var iconSize: CGFloat { 19 * scale }

    /// The button size chosen here, and a little more for people who have large
    /// text everywhere. Not all of it, as the picture needs the room.
    var scale: Double { buttonScale * min(max(textScale, 1), 1.15) }
    @Published var textScale: Double = 1

    func resetImage() {
        brightness = 0
        contrast = 1
        filterStrength = 1
        filter = .none
    }
}

/// Text the app has read, kept on the device so a label can be found again
/// without pointing the camera at it a second time.
@MainActor
final class ReadingHistory: ObservableObject {
    struct Entry: Codable, Identifiable, Equatable {
        var id = UUID()
        var text: String
        var date: Date
    }

    @Published private(set) var entries: [Entry] = []

    private let key = "readingHistory"
    private let limit = 50

    init() { load() }

    func add(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, entries.first?.text != trimmed else { return }
        entries.insert(Entry(text: trimmed, date: .now), at: 0)
        if entries.count > limit { entries.removeLast(entries.count - limit) }
        save()
    }

    func remove(at offsets: IndexSet) {
        entries.remove(atOffsets: offsets)
        save()
    }

    func clear() {
        entries.removeAll()
        save()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([Entry].self, from: data)
        else { return }
        entries = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}

enum Haptics {
    static func tap(_ enabled: Bool) {
        #if !targetEnvironment(macCatalyst)
        guard enabled else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }

    static func success(_ enabled: Bool) {
        #if !targetEnvironment(macCatalyst)
        guard enabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
    }
}
