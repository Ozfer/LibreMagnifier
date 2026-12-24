import SwiftUI
import WatchConnectivity

@main
struct WatchApp: App {
    @StateObject private var remote = Remote()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup { RemoteView(remote: remote) }
            .onChange(of: phase) { _, new in if new == .active { remote.ask() } }
    }
}

/// Works the magnifier on the phone.
@MainActor
final class Remote: NSObject, ObservableObject {
    @Published private(set) var state = RemoteState()
    @Published private(set) var isReachable = false
    @Published var zoom = 1.0
    private var turned = Date.distantPast
    private var sending: Task<Void, Never>?

    override init() {
        super.init()
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func ask() { send(.state) }

    func send(_ command: RemoteCommand) {
        guard WCSession.default.isReachable else { isReachable = false; return }
        WCSession.default.sendMessage(command.message, replyHandler: nil) { _ in
            Task { @MainActor in self.isReachable = WCSession.default.isReachable }
        }
    }

    /// The crown was turned. Sent a few times a second at most, the last
    /// position always.
    func zoomTurned() {
        guard abs(zoom - state.zoom) > 0.02 else { return }
        turned = .now
        guard sending == nil else { return }
        sending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard let self else { return }
            self.sending = nil
            self.send(.zoom(self.zoom))
        }
    }

    func step(up: Bool) {
        zoom = min(max(zoom * (up ? 1.5 : 1 / 1.5), state.least), state.most)
        zoomTurned()
    }

    fileprivate func received(_ message: [String: Any]) {
        isReachable = WCSession.default.isReachable
        guard let new = RemoteState(message) else { return }
        state = new
        // Not while the crown is turning: the phone's answer is a moment old.
        if Date.now.timeIntervalSince(turned) > 1 { zoom = min(max(new.zoom, new.least), new.most) }
    }
}

extension Remote: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let context = session.receivedApplicationContext
        Task { @MainActor in self.received(context); self.ask() }
    }
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.isReachable = WCSession.default.isReachable
            self.ask()
        }
    }
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        Task { @MainActor in self.received(message) }
    }
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        Task { @MainActor in self.received(context) }
    }
}

struct RemoteView: View {
    @ObservedObject var remote: Remote

    var body: some View {
        if remote.isReachable {
            controls
        } else {
            VStack(spacing: 10) {
                Image(systemName: "iphone").font(.system(size: 36))
                Text("Open LibreMagnifier on your iPhone").multilineTextAlignment(.center)
            }
            .onTapGesture { remote.ask() }
        }
    }

    private var controls: some View {
        VStack(spacing: 8) {
            Button { remote.send(.freeze) } label: {
                Label(remote.state.frozen ? "Resume" : "Freeze",
                      systemImage: remote.state.frozen ? "play.fill" : "pause.fill")
                    .font(.title3.bold())
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .tint(remote.state.frozen ? .green : .orange)

            HStack(spacing: 6) {
                step("minus", "Zoom out", up: false)
                Text(verbatim: String(format: "%.1f×", remote.zoom))
                    .font(.headline).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
                    .frame(maxWidth: .infinity)
                step("plus", "Zoom in", up: true)
            }

            if let light = remote.state.light {
                Button { remote.send(.light) } label: {
                    Label("Light", systemImage: light ? "flashlight.on.fill" : "flashlight.off.fill")
                        .frame(maxWidth: .infinity)
                }
                .tint(light ? .yellow : nil)
            }
        }
        .focusable()
        .digitalCrownRotation($remote.zoom, from: remote.state.least, through: remote.state.most,
                              sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
        .onChange(of: remote.zoom) { _, _ in remote.zoomTurned() }
    }

    private func step(_ symbol: String, _ name: LocalizedStringKey, up: Bool) -> some View {
        Button { remote.step(up: up) } label: { Image(systemName: symbol).font(.title3.bold()) }
            .accessibilityLabel(name)
    }
}
