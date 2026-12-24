import AppIntents
import SwiftUI

/// Options an intent leaves behind for the app to pick up as it launches.
///
/// An intent that opens the app cannot reach the running view directly, so it
/// parks its request here and `MagnifierScreen` applies it.
enum LaunchRequest {
    private static let lightKey = "launch.light"
    private static let zoomKey = "launch.zoom"
    static let arrived = Notification.Name("launchRequestArrived")

    static func set(light: Bool, zoom: Double?) {
        let d = UserDefaults.standard
        if light { d.set(true, forKey: lightKey) }
        if let zoom { d.set(zoom, forKey: zoomKey) }
        // The app may already be open, in which case nothing appears again.
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: arrived, object: nil)
        }
    }

    /// Reads and clears the pending request.
    static func take() -> (light: Bool, zoom: Double?) {
        let d = UserDefaults.standard
        let light = d.bool(forKey: lightKey)
        let zoom = d.object(forKey: zoomKey) as? Double
        d.removeObject(forKey: lightKey)
        d.removeObject(forKey: zoomKey)
        return (light, zoom)
    }
}

struct OpenMagnifier: AppIntent {
    static var title: LocalizedStringResource = "Open Magnifier"
    static var description = IntentDescription(
        "Opens LibreMagnifier, optionally with the light on and at a set magnification.")
    static var openAppWhenRun = true

    @Parameter(title: "Turn the light on", default: false)
    var light: Bool

    @Parameter(title: "Magnification", default: .asLeft)
    var zoom: ZoomChoice

    func perform() async throws -> some IntentResult {
        LaunchRequest.set(light: light, zoom: zoom.value)
        return .result()
    }
}

/// A light-on shortcut worth its own entry: it is the thing people reach for
/// in a dim restaurant, and it should be one press of the Action button.
struct OpenMagnifierWithLight: AppIntent {
    static var title: LocalizedStringResource = "Magnify with the light on"
    static var description = IntentDescription(
        "Opens LibreMagnifier with the light on, ready to read a menu in the dark.")
    static var openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        LaunchRequest.set(light: true, zoom: 3)
        return .result()
    }
}

enum ZoomChoice: String, AppEnum {
    case asLeft, x1, x2, x5, x10

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Magnification")
    static var caseDisplayRepresentations: [ZoomChoice: DisplayRepresentation] = [
        .asLeft: "As left",
        .x1: "1×", .x2: "2×", .x5: "5×", .x10: "10×"
    ]

    var value: Double? {
        switch self {
        case .asLeft: return nil
        case .x1: return 1
        case .x2: return 2
        case .x5: return 5
        case .x10: return 10
        }
    }
}
