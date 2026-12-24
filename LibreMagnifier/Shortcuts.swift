import AppIntents

/// Makes both intents available to Siri, the Shortcuts app, and the Action
/// button.
struct MagnifierShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenMagnifier(),
            phrases: [
                "Open \(.applicationName)",
                "Magnify with \(.applicationName)"
            ],
            shortTitle: "Magnify",
            systemImageName: "magnifyingglass")

        AppShortcut(
            intent: OpenMagnifierWithLight(),
            phrases: [
                "Magnify with the light on in \(.applicationName)",
                "\(.applicationName) with light"
            ],
            shortTitle: "Magnify with light",
            systemImageName: "flashlight.on.fill")
    }
}
