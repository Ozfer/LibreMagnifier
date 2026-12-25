import CoreMotion
import SwiftUI

/// How far the phone is turned from what the interface shows. When rotation is
/// locked the interface stays put, and this lets the icons turn instead.
@MainActor
final class Upright: ObservableObject {
    @Published private(set) var degrees: Double = 0

    private let motion = CMMotionManager()
    private var device: Double = 0
    private var lastInterface: Double?
    private var differing = 0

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
        // Leaning over a page is enough to tell. Flat on a table, keep the last.
        if hypot(x, y) > 0.35 {
            if abs(y) > abs(x) * 1.4 { device = y < 0 ? 0 : 180 }
            else if abs(x) > abs(y) * 1.4 { device = x < 0 ? 90 : 270 }
        }

        let scene = UIApplication.shared.mainScene
        let interface: Double
        switch scene?.interfaceOrientation {
        case .landscapeRight:     interface = 90
        case .landscapeLeft:      interface = 270
        case .portraitUpsideDown: interface = 180
        default:                  interface = 0
        }
        // When the screen has just turned by itself, it knows best.
        if interface != lastInterface { lastInterface = interface; device = interface }
        let turn = (device - interface + 360).truncatingRemainder(dividingBy: 360)
        // Waits a moment, since the screen may be about to turn as well.
        differing = turn == degrees ? 0 : differing + 1
        if turn != degrees, turn == 0 || differing > 3 { withAnimation(.easeInOut(duration: 0.25)) { degrees = turn } }
    }
}
