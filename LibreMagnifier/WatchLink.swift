import Foundation
#if canImport(WatchConnectivity) && !targetEnvironment(macCatalyst)
import WatchConnectivity
#endif

/// Lets an Apple Watch work the magnifier while the phone is on a stand.
@MainActor
final class WatchLink: NSObject, ObservableObject {
    var perform: (RemoteCommand) -> Void = { _ in }
    private var state = RemoteState()
    private var sending: Task<Void, Never>?

    #if canImport(WatchConnectivity) && !targetEnvironment(macCatalyst)
    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// At most a few times a second, since zoom changes with every movement.
    func tell(_ new: RemoteState) {
        state = new
        guard sending == nil else { return }
        sending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            self?.sending = nil
            self?.send()
        }
    }

    private func send() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isWatchAppInstalled else { return }
        try? session.updateApplicationContext(state.message)
        if session.isReachable { session.sendMessage(state.message, replyHandler: nil) }
    }

    fileprivate func received(_ message: [String: Any]) {
        guard let command = RemoteCommand(message) else { return }
        if command == .state { send() } else { perform(command) }
    }
    #else
    func start() {}
    func tell(_ new: RemoteState) {}
    #endif
}

#if canImport(WatchConnectivity) && !targetEnvironment(macCatalyst)
extension WatchLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.send() }
    }
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.send() }
    }
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        Task { @MainActor in self.received(message) }
    }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    /// Another watch was put on.
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
}
#endif
