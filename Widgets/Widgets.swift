import AppIntents
import SwiftUI
import WidgetKit

@main
struct MagnifierWidgets: WidgetBundle {
    var body: some Widget {
        MagnifyWidget()
        MagnifyWithLightWidget()
        if #available(iOS 18.0, *) {
            MagnifyControl()
            MagnifyWithLightControl()
        }
    }
}

// MARK: - Home Screen and Lock Screen

/// The widgets only open the app, so there is one entry and it never expires.
struct LaunchEntry: TimelineEntry { let date: Date }

struct LaunchProvider: TimelineProvider {
    func placeholder(in context: Context) -> LaunchEntry { LaunchEntry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (LaunchEntry) -> Void) {
        completion(LaunchEntry(date: .now))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<LaunchEntry>) -> Void) {
        completion(Timeline(entries: [LaunchEntry(date: .now)], policy: .never))
    }
}

struct LaunchView: View {
    @Environment(\.widgetFamily) private var family
    let title: String
    let symbol: String
    let url: String

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: symbol).font(.system(size: 26, weight: .bold))
                }
            case .accessoryRectangular:
                Label(title, systemImage: symbol).font(.headline)
            case .accessoryInline:
                Label(title, systemImage: symbol)
            default:
                VStack(spacing: 10) {
                    Image(systemName: symbol).font(.system(size: 54, weight: .bold))
                    Text(title)
                        .font(.system(size: 20, weight: .bold))
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.7)
                }
                .foregroundStyle(.white)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .widgetURL(URL(string: url))
        .containerBackground(.black, for: .widget)
    }
}

private let families: [WidgetFamily] = [
    .systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline
]

struct MagnifyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "magnify", provider: LaunchProvider()) { _ in
            LaunchView(title: "Magnify", symbol: "magnifyingglass", url: "libremagnifier://open")
        }
        .configurationDisplayName("Magnify")
        .description("Opens the magnifier.")
        .supportedFamilies(families)
    }
}

struct MagnifyWithLightWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "magnifyLight", provider: LaunchProvider()) { _ in
            LaunchView(title: "Magnify with light", symbol: "flashlight.on.fill",
                       url: "libremagnifier://light")
        }
        .configurationDisplayName("Magnify with light")
        .description("Opens the magnifier at 3× with the light on.")
        .supportedFamilies(families)
    }
}

// MARK: - Control Center, Lock Screen buttons and the Action button

@available(iOS 18.0, *)
struct MagnifyControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "magnifyControl") {
            ControlWidgetButton(action: OpenMagnifier()) {
                Label("Magnify", systemImage: "magnifyingglass")
            }
        }
        .displayName("Magnify")
    }
}

@available(iOS 18.0, *)
struct MagnifyWithLightControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "magnifyLightControl") {
            ControlWidgetButton(action: OpenMagnifierWithLight()) {
                Label("Magnify with light", systemImage: "flashlight.on.fill")
            }
        }
        .displayName("Magnify with light")
    }
}
