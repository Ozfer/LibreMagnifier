import CoreImage
import SwiftUI

/// What the magnifier shows, for a second screen to show as well.
struct TVPicture: Equatable {
    var image: CIImage?
    var filter = MagnifierFilter.none
    var brightness = 0.0
    var contrast = 1.0
    var strength = 1.0
    var mirrored = false
    var scale: CGFloat = 1
    var offset = CGSize.zero
    var rotation = Angle.zero
    /// The size of the magnifier on the phone, which the offset is measured in.
    var phone = CGSize.zero
}

/// Through AirPlay's Screen Mirroring or a cable, a TV shows the picture alone,
/// as large as it goes, and the buttons stay on the phone.
@MainActor
final class TVScreen: ObservableObject {
    static let shared = TVScreen()
    @Published var picture = TVPicture()
    @Published fileprivate(set) var isConnected = false
}

private struct TVView: View {
    @ObservedObject var tv = TVScreen.shared

    var body: some View {
        GeometryReader { geo in
            let p = tv.picture
            ImageCanvas(image: p.image, filter: p.filter, brightness: p.brightness, contrast: p.contrast,
                        strength: p.strength, orientation: p.mirrored ? .upMirrored : .up)
                .rotationEffect(p.rotation)
                .scaleEffect(p.scale)
                .offset(Self.offset(p, on: geo.size))
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
        }
        .background(.black)
        .ignoresSafeArea()
        .environment(\.layoutDirection, .leftToRight)
    }

    /// Keeps the same spot in the middle of both screens.
    static func offset(_ p: TVPicture, on tv: CGSize) -> CGSize {
        guard let size = p.image?.extent.size, size.width > 0, size.height > 0,
              p.phone.width > 0, p.phone.height > 0 else { return .zero }
        let there = max(tv.width / size.width, tv.height / size.height)
        let here = max(p.phone.width / size.width, p.phone.height / size.height)
        return CGSize(width: p.offset.width * there / here, height: p.offset.height * there / here)
    }
}

final class TVSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: TVView())
        window.isHidden = false
        self.window = window
        TVScreen.shared.isConnected = true
    }

    func sceneDidDisconnect(_ scene: UIScene) { TVScreen.shared.isConnected = false }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication, configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        if session.role == .windowExternalDisplayNonInteractive {
            configuration.delegateClass = TVSceneDelegate.self
        }
        return configuration
    }
}

extension UIApplication {
    /// The app's own window, and not one on a TV.
    var mainScene: UIWindowScene? {
        connectedScenes.first { $0.session.role == .windowApplication } as? UIWindowScene
    }
}
