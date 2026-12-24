import AVKit
import SwiftUI

/// Lets either volume button freeze and unfreeze, so there is no need to find
/// anything on screen. iOS delivers these presses only while the camera runs.
struct VolumeButtons: UIViewRepresentable {
    let action: () -> Void

    final class Coordinator { var action: () -> Void = {} }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = true
        #if !targetEnvironment(macCatalyst)
        if #available(iOS 17.2, *) {
            let coordinator = context.coordinator
            view.addInteraction(AVCaptureEventInteraction { event in
                if event.phase == .ended { coordinator.action() }
            })
        }
        #endif
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.action = action
    }
}
