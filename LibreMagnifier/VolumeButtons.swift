import AVKit
import SwiftUI

/// What the volume buttons do. One press can only mean one thing.
enum VolumeAction: String, CaseIterable, Identifiable {
    case freeze, zoom, off

    var id: String { rawValue }
    var label: String {
        switch self {
        case .freeze: return "Freeze"
        case .zoom:   return "Zoom"
        case .off:    return "Off"
        }
    }
}

/// Reports volume button presses, so there is no need to find anything on
/// screen. iOS delivers these presses only while the camera runs.
struct VolumeButtons: UIViewRepresentable {
    let enabled: Bool
    /// True for volume up, false for volume down.
    let action: (Bool) -> Void

    final class Coordinator {
        var action: (Bool) -> Void = { _ in }
        var interaction: (any UIInteraction)?
    }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        #if !targetEnvironment(macCatalyst)
        if #available(iOS 17.2, *) {
            let coordinator = context.coordinator
            let interaction = AVCaptureEventInteraction(
                primary: { if $0.phase == .ended { coordinator.action(false) } },
                secondary: { if $0.phase == .ended { coordinator.action(true) } })
            view.addInteraction(interaction)
            coordinator.interaction = interaction
        }
        #endif
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.action = action
        #if !targetEnvironment(macCatalyst)
        if #available(iOS 17.2, *) {
            // When off, the buttons go back to changing the volume.
            (context.coordinator.interaction as? AVCaptureEventInteraction)?.isEnabled = enabled
        }
        #endif
    }
}
