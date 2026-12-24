import AVKit
import SwiftUI

/// What the volume buttons do. Zoom is on the Camera Control instead, where
/// sliding a finger suits it better.
enum VolumeAction: String, CaseIterable, Identifiable {
    case freeze, off

    var id: String { rawValue }
    var label: String {
        switch self {
        case .freeze: return "Freeze"
        case .off:    return "Off"
        }
    }
}

/// Reports presses of the volume buttons and the Camera Control, so there is no
/// need to find anything on screen. iOS delivers these presses only while the camera runs.
struct VolumeButtons: UIViewRepresentable {
    let enabled: Bool
    let action: () -> Void

    final class Coordinator {
        var action: () -> Void = {}
        var interaction: (any UIInteraction)?
    }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        #if !targetEnvironment(macCatalyst)
        if #available(iOS 17.2, *) {
            let coordinator = context.coordinator
            let interaction = AVCaptureEventInteraction(
                primary: { if $0.phase == .ended { coordinator.action() } },
                secondary: { if $0.phase == .ended { coordinator.action() } })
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
