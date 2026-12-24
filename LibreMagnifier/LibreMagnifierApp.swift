import SwiftUI

@main
struct LibreMagnifierApp: App {
    var body: some Scene {
        WindowGroup {
            MagnifierScreen()
                .preferredColorScheme(.dark)
                .statusBarHidden()
        }
    }
}
