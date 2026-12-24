import AVFoundation
import CoreImage
import Combine
import UIKit

/// Wraps `AVCaptureSession` for magnifier use.
///
/// Everything a magnifier needs that other apps charge for lives here: high
/// maximum zoom, manual focus, stabilisation, and 4K/60fps capture.
@MainActor
final class CameraController: NSObject, ObservableObject {

    enum State: Equatable {
        case idle
        case unavailable(String)
        case running
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var frame: CIImage?
    @Published private(set) var maxZoom: Double = 1
    @Published private(set) var torchAvailable = false
    @Published private(set) var supportsHighFrameRate = false

    @Published var zoom: Double = 1 { didSet { applyZoom() } }
    @Published var torchLevel: Double = 0 { didSet { applyTorch() } }
    @Published var manualFocus: Double? { didSet { applyManualFocus() } }
    @Published var stabilise = true { didSet { applyStabilisation() } }
    @Published var highQuality = false { didSet { reconfigureQuality() } }
    @Published var usingFrontCamera = false

    private let session = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    private let queue = DispatchQueue(label: "dev.libremagnifier.capture")
    private var device: AVCaptureDevice?

    var captureSession: AVCaptureSession { session }

    // MARK: - Lifecycle

    func start() async {
        guard state != .running else { return }

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            break
        case .notDetermined:
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            guard granted else {
                state = .unavailable("LibreMagnifier needs camera access to magnify. "
                                     + "Enable it in Settings › LibreMagnifier.")
                return
            }
        default:
            state = .unavailable("Camera access is off. "
                                 + "Enable it in Settings › LibreMagnifier.")
            return
        }

        guard configure() else {
            #if targetEnvironment(macCatalyst)
            state = .unavailable("No camera found. Connect one, or use a nearby iPhone "
                                 + "as a Continuity Camera. You can also magnify a "
                                 + "photo from your library.")
            #else
            state = .unavailable("No camera on this device. "
                                 + "You can still magnify a photo from your library.")
            #endif
            return
        }

        let session = self.session
        await withCheckedContinuation { continuation in
            queue.async {
                session.startRunning()
                continuation.resume()
            }
        }
        state = .running
    }

    func stop() {
        let session = self.session
        queue.async { session.stopRunning() }
        setTorch(0)
        state = .idle
    }

    func flipCamera() {
        usingFrontCamera.toggle()
        session.beginConfiguration()
        session.inputs.forEach(session.removeInput)
        session.commitConfiguration()
        _ = configure()
    }

    // MARK: - Configuration

    private func configure() -> Bool {
        let position: AVCaptureDevice.Position = usingFrontCamera ? .front : .back

        guard let device = Self.camera(at: position),
              let input = try? AVCaptureDeviceInput(device: device) else { return false }

        self.device = device

        session.beginConfiguration()
        session.sessionPreset = highQuality ? .hd4K3840x2160 : .high

        if session.canAddInput(input) { session.addInput(input) } else {
            session.commitConfiguration(); return false
        }

        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(output) { session.addOutput(output) }

        session.commitConfiguration()

        // The wide-angle lens on recent iPhones reports a very large max zoom;
        // cap it so the slider stays usable and the image stays worth looking at.
        maxZoom = min(device.activeFormat.videoMaxZoomFactor, 25)
        torchAvailable = device.hasTorch
        supportsHighFrameRate = device.formats.contains {
            $0.videoSupportedFrameRateRanges.contains { $0.maxFrameRate >= 60 }
        }

        applyStabilisation()
        return true
    }

    /// Finds a camera, preferring `position` but never insisting on it.
    ///
    /// Macs report every camera — the built-in one and a Continuity iPhone
    /// alike — as `.unspecified`, so asking for `.back` finds nothing and the
    /// app wrongly concludes the machine has no camera. Multi-lens types do
    /// not exist on macOS either, so they are only requested where they can
    /// occur.
    static func camera(at position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        var types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera]
        #if targetEnvironment(macCatalyst)
        types += [.external, .continuityCamera]
        #else
        if position == .back {
            types = [.builtInTripleCamera, .builtInDualWideCamera, .builtInWideAngleCamera]
        }
        #endif

        func find(_ p: AVCaptureDevice.Position) -> AVCaptureDevice? {
            AVCaptureDevice.DiscoverySession(
                deviceTypes: types, mediaType: .video, position: p).devices.first
        }

        return find(position) ?? find(.unspecified) ?? AVCaptureDevice.default(for: .video)
    }

    /// True when there is more than one camera to switch between.
    static var hasMultipleCameras: Bool {
        camera(at: .front) != nil && camera(at: .back) != nil
            && camera(at: .front) != camera(at: .back)
    }

    private func reconfigureQuality() {
        guard let device else { return }
        session.beginConfiguration()
        let preset: AVCaptureSession.Preset = highQuality ? .hd4K3840x2160 : .high
        if session.canSetSessionPreset(preset) { session.sessionPreset = preset }
        session.commitConfiguration()

        guard highQuality, supportsHighFrameRate else { return }
        let sixty = device.formats.filter {
            $0.videoSupportedFrameRateRanges.contains { $0.maxFrameRate >= 60 }
        }.last
        guard let format = sixty else { return }
        withDevice {
            $0.activeFormat = format
            $0.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 60)
            $0.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 60)
        }
    }

    // MARK: - Controls

    private func applyZoom() {
        withDevice { $0.videoZoomFactor = max(1, min(zoom, $0.activeFormat.videoMaxZoomFactor)) }
    }

    private func applyTorch() { setTorch(torchLevel) }

    private func setTorch(_ level: Double) {
        guard let device, device.hasTorch else { return }
        withDevice {
            if level <= 0.01 {
                $0.torchMode = .off
            } else {
                try? $0.setTorchModeOn(level: Float(min(level, 1)))
            }
        }
    }

    /// Tap to focus at a point in the preview, in normalised (0...1) coordinates.
    func focus(at point: CGPoint) {
        manualFocus = nil
        withDevice {
            if $0.isFocusPointOfInterestSupported {
                $0.focusPointOfInterest = point
                if $0.isFocusModeSupported(.autoFocus) { $0.focusMode = .autoFocus }
            }
            if $0.isExposurePointOfInterestSupported {
                $0.exposurePointOfInterest = point
                if $0.isExposureModeSupported(.autoExpose) { $0.exposureMode = .autoExpose }
            }
        }
    }

    func lockFocus() {
        withDevice {
            if $0.isFocusModeSupported(.locked) { $0.focusMode = .locked }
            if $0.isExposureModeSupported(.locked) { $0.exposureMode = .locked }
        }
    }

    private func applyManualFocus() {
        guard let manualFocus else { return }
        withDevice {
            guard $0.isFocusModeSupported(.locked) else { return }
            $0.setFocusModeLocked(lensPosition: Float(manualFocus))
        }
    }

    private func applyStabilisation() {
        guard let connection = output.connection(with: .video) else { return }
        let mode: AVCaptureVideoStabilizationMode = stabilise ? .auto : .off
        if connection.isVideoStabilizationSupported {
            connection.preferredVideoStabilizationMode = mode
        }
    }

    private func withDevice(_ body: (AVCaptureDevice) -> Void) {
        guard let device else { return }
        do {
            try device.lockForConfiguration()
            body(device)
            device.unlockForConfiguration()
        } catch {
            // A transient lock failure only loses this one adjustment.
        }
    }
}

// MARK: - Frames

extension CameraController: AVCaptureVideoDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let image = CIImage(cvPixelBuffer: buffer)
        Task { @MainActor [weak self] in self?.frame = image }
    }
}
