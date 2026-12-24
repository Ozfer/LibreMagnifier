import SwiftUI

@main
struct LibreMagnifierApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @ObservedObject private var language = AppLanguage.shared

    var body: some Scene {
        WindowGroup {
            MagnifierScreen()
                .preferredColorScheme(.dark)
                .statusBarHidden()
                .environment(\.locale, language.locale)
                .environment(\.layoutDirection, language.isRightToLeft ? .rightToLeft : .leftToRight)
                .onChange(of: language.isRightToLeft, initial: true) { _, _ in setWindowDirection() }
        }
        .commands { KeyboardMenus(actions: .shared, language: language) }
    }

    /// Sheets take their direction from the window, not from the view that
    /// opened them.
    private func setWindowDirection() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.traitOverrides.layoutDirection = language.isRightToLeft ? .rightToLeft : .leftToRight
        }
    }
}
