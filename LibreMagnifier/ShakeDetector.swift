import SwiftUI

/// A shake gesture, used to hide and show the controls.
///
/// Several magnifiers offer this, and it earns its place here: it clears the
/// screen without having to find a button, which is the hard part when you
/// cannot see the screen well.
extension UIDevice {
    static let shakeNotification = Notification.Name("dev.libremagnifier.shake")
}

extension UIWindow {
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        guard motion == .motionShake else { return }
        NotificationCenter.default.post(name: UIDevice.shakeNotification, object: nil)
    }
}

struct ShakeHandler: ViewModifier {
    let enabled: Bool
    let action: () -> Void

    func body(content: Content) -> some View {
        content.onReceive(
            NotificationCenter.default.publisher(for: UIDevice.shakeNotification)
        ) { _ in
            if enabled { action() }
        }
    }
}

extension View {
    func onShake(enabled: Bool, perform action: @escaping () -> Void) -> some View {
        modifier(ShakeHandler(enabled: enabled, action: action))
    }
}

/// Wraps UIActivityViewController so a magnified image can be sent by
/// Messages, Mail or anything else — not only saved to Photos.
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
