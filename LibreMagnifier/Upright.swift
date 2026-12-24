import CoreMotion
import SwiftUI

/// How far the phone is turned from what the interface shows. When rotation is
/// locked the interface stays put, and this lets the icons turn instead.
@MainActor
final class Upright: ObservableObject {
    @Published private(set) var degrees: Double = 0

    private let motion = CMMotionManager()
    private var device: Double = 0

    func start() {
        #if !targetEnvironment(macCatalyst)
        guard motion.isAccelerometerAvailable, !motion.isAccelerometerActive else { return }
        motion.accelerometerUpdateInterval = 0.25
        motion.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
            guard let a = data?.acceleration else { return }
            MainActor.assumeIsolated { self?.update(x: a.x, y: a.y) }
        }
        #endif
    }

    func stop() { motion.stopAccelerometerUpdates() }

    private func update(x: Double, y: Double) {
        // Only when clearly held one way; flat on a table, keep the last.
        if y < -0.75 { device = 0 } else if y > 0.75 { device = 180 }
        else if x < -0.75 { device = 90 } else if x > 0.75 { device = 270 }

        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let interface: Double
        switch scene?.interfaceOrientation {
        case .landscapeRight:     interface = 90
        case .landscapeLeft:      interface = 270
        case .portraitUpsideDown: interface = 180
        default:                  interface = 0
        }
        let turn = (device - interface + 360).truncatingRemainder(dividingBy: 360)
        if turn != degrees { withAnimation(.easeInOut(duration: 0.25)) { degrees = turn } }
    }
}
