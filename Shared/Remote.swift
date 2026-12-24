import Foundation

/// What the watch and the phone tell each other.
struct RemoteState: Equatable {
    var frozen = false
    /// Nil when there is no light to switch.
    var light: Bool?
    var zoom = 1.0
    var least = 1.0
    var most = 10.0

    var message: [String: Any] {
        var all: [String: Any] = ["frozen": frozen, "zoom": zoom, "least": least, "most": most]
        if let light { all["light"] = light }
        return all
    }

    init() {}

    init?(_ message: [String: Any]) {
        guard let frozen = message["frozen"] as? Bool, let zoom = message["zoom"] as? Double,
              let least = message["least"] as? Double, let most = message["most"] as? Double,
              most > least else { return nil }
        (self.frozen, self.zoom, self.least, self.most) = (frozen, zoom, least, most)
        light = message["light"] as? Bool
    }
}

enum RemoteCommand: Equatable {
    case freeze, light, zoom(Double), state

    var message: [String: Any] {
        switch self {
        case .freeze: return ["do": "freeze"]
        case .light:  return ["do": "light"]
        case .state:  return ["do": "state"]
        case .zoom(let to): return ["do": "zoom", "to": to]
        }
    }

    init?(_ message: [String: Any]) {
        switch message["do"] as? String {
        case "freeze": self = .freeze
        case "light":  self = .light
        case "state":  self = .state
        case "zoom":
            guard let to = message["to"] as? Double, to.isFinite else { return nil }
            self = .zoom(to)
        default: return nil
        }
    }
}
