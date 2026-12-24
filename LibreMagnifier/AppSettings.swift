import SwiftUI

/// User settings, persisted so the app opens the way it was left — which matters
/// for anyone who sets it up once for their eyes and never changes it again.
@MainActor
final class AppSettings: ObservableObject {
    @AppStorage("filter")        var filterRaw: String = MagnifierFilter.none.rawValue
    @AppStorage("brightness")    var brightness: Double = 0
    @AppStorage("contrast")      var contrast: Double = 1
    @AppStorage("stabilise")     var stabilise: Bool = true
    @AppStorage("highQuality")   var highQuality: Bool = false
    @AppStorage("readingGuide")  var readingGuide: Bool = false
    @AppStorage("guidePosition") var guidePosition: Double = 0.5
    @AppStorage("showControls")  var showControls: Bool = true

    var filter: MagnifierFilter {
        get { MagnifierFilter(rawValue: filterRaw) ?? .none }
        set { filterRaw = newValue.rawValue }
    }
}
