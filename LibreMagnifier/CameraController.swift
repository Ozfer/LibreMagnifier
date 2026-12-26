import AVFoundation
import os
import CoreImage
import Combine
import UIKit

/// Wraps `AVCaptureSession` for magnifier use.
///
/// Zoom, focus, light, stabilisation and stills.
@MainActor
final class CameraController: NSObject, ObservableObject {

    enum State: Equatable {
        case idle
        case unavailable(String)
        case running
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var frame: CIImage?
    @Published private(set) var maxZoom: Double = 1 { didSet { if maxZoom != oldValue { addCameraControl() } } }
    @Published private(set) var torchAvailable = false
    @Published private(set) var supports4K = false
    @Published private(set) var hasMultipleCameras = false

    @Published var zoom: Double = 1 { didSet { applyZoom(); showZoomOnControl() } }
    @Published var torchLevel: Double = 0 {
        didSet {
            applyTorch()
            if torchLevel <= 0.01, oldValue > 0.01 { leaveLightOff = true }
        }
    }
    /// Someone who puts the light out does not want it straight back on.
    private var leaveLightOff = false
    @Published var manualFocus: Double? { didSet { applyManualFocus() } }
    @Published var stabilise = true { didSet { applyStabilisation() } }
    @Published var highQuality = false { didSet { reconfigureQuality() } }
    @Published var usingFrontCamera = false
    /// Steadies up and down only, in software.
    @Published var steadyLines = false { didSet { steadyLinesChanged() } }
    /// Back lenses that can be picked by hand, when there is more than one.
    @Published private(set) var lenses: [Lens] = []
    /// Nil lets iOS switch lenses by itself.
    @Published private(set) var lens: Lens?
    /// True when iOS keeps the camera running behind other apps.
    @Published private(set) var worksInBackground = false

    enum Lens: String, CaseIterable, Identifiable {
        case ultraWide, wide, telephoto
        var id: String { rawValue }
        var type: AVCaptureDevice.DeviceType {
            switch self {
            case .ultraWide: return .builtInUltraWideCamera
            case .wide:      return .builtInWideAngleCamera
            case .telephoto: return .builtInTelephotoCamera
            }
        }
        var label: String {
            switch self {
            case .ultraWide: return "Close-up"
            case .wide:      return "Main"
            case .telephoto: return "Telephoto"
            }
        }
    }

    /// The device's own zoom factor at what people call 1×. Cameras that
    /// include an ultra-wide lens count from that lens instead.
    private var baseZoom: Double = 1
    /// The camera's share of the zoom. The rest is cut out of the picture.
    private var lensZoom: Double = 1
    private var closeup = Closeup()
    nonisolated private let cutting = OSAllocatedUnfairLock(initialState: Closeup())
    nonisolated let steadier = LineSteadier()
    nonisolated private let steadyFlag = OSAllocatedUnfairLock(initialState: false)
    /// False while a held picture is on screen and new frames have no use.
    nonisolated private let framesWanted = OSAllocatedUnfairLock(initialState: true)
    private var sleepTask: Task<Void, Never>?
    private var asleep = false
    private var powerWatchers: [AnyCancellable] = []

    private let session = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    private let photoOutput = AVCapturePhotoOutput()
    private var stillDelegate: StillDelegate?
    private let queue = DispatchQueue(label: "dev.libremagnifier.capture")
    private var device: AVCaptureDevice?
    /// Goes to the system log on this device only.
    private let log = Logger(subsystem: "dev.libremagnifier.LibreMagnifier", category: "camera")
    #if targetEnvironment(macCatalyst)
    /// Every camera the Mac can reach, a nearby iPhone's included.
    @Published private(set) var macCameras: [AVCaptureDevice] = []
    @Published private(set) var macCameraID: String?
    private var watchers: [AnyCancellable] = []
    #endif
    private var rotationAngle: CGFloat = 0
    #if !targetEnvironment(macCatalyst)
    private var orientation = UIInterfaceOrientation.portrait
    private var turning: AVCaptureDevice.RotationCoordinator?
    private var turningWatch: NSKeyValueObservation?
    #endif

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
                state = .unavailable("Camera access is off. Turn it on in Settings.")
                return
            }
        default:
            state = .unavailable("Camera access is off. Turn it on in Settings.")
            return
        }

        guard configure() else {
            #if targetEnvironment(macCatalyst)
            state = .unavailable("No camera found. Connect one, or use a nearby iPhone. You can still magnify a photo.")
            #else
            state = .unavailable("No camera found. You can still magnify a photo.")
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
        applyFrameRate()
        watchPower()
        log.notice("Camera running: \(session.isRunning)")
    }

    func stop() {
        sleepTask?.cancel()
        asleep = false
        let session = self.session
        queue.async { session.stopRunning() }
        setTorch(0)
        state = .idle
    }

    // MARK: - Saving power

    /// Stops drawing new frames while a held picture is on screen, and turns
    /// the camera off if it stays there. The wait keeps a quick look instant.
    func rest() {
        guard state == .running else { return }
        framesWanted.withLock { $0 = false }
        sleepTask?.cancel()
        sleepTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            // The sharper still of the held picture may be on its way.
            while let self, self.stillDelegate != nil, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
            }
            guard let self, !Task.isCancelled, self.state == .running else { return }
            self.asleep = true
            let session = self.session
            self.queue.async { session.stopRunning() }
            self.log.notice("Camera asleep")
        }
    }

    func wake() {
        sleepTask?.cancel()
        framesWanted.withLock { $0 = true }
        guard asleep else { return }
        asleep = false
        let session = self.session
        queue.async { [weak self] in
            session.startRunning()
            // The light and the frame rate go when the camera does.
            Task { @MainActor in
                guard let self, self.state == .running, !self.asleep else { return }
                self.applyFrameRate()
                self.applyZoom()
                if self.torchLevel > 0.01 { self.applyTorch() }
                self.log.notice("Camera awake")
            }
        }
    }

    /// A picture of what is in front of the camera now, waking it if need be.
    func freshFrame() async -> CIImage? {
        guard state == .running else { return nil }
        let old = frame
        wake()
        for _ in 0..<100 {
            if let frame, frame !== old { return frame }
            try? await Task.sleep(for: .milliseconds(30))
        }
        return nil
    }

    private func watchPower() {
        guard powerWatchers.isEmpty else { return }
        for name in [Notification.Name.NSProcessInfoPowerStateDidChange,
                     ProcessInfo.thermalStateDidChangeNotification] {
            NotificationCenter.default.publisher(for: name)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    MainActor.assumeIsolated { self?.applyFrameRate() }
                }
                .store(in: &powerWatchers)
        }
    }

    /// 30 a second looks smooth and is plenty for print. Half that when the
    /// battery is being saved or the device is hot.
    private func applyFrameRate() {
        guard let device else { return }
        let info = ProcessInfo.processInfo
        let saving = info.isLowPowerModeEnabled
            || info.thermalState == .serious || info.thermalState == .critical
        let wanted: Double = saving ? 15 : 30
        // A rate the camera does not offer raises, so stay inside its ranges.
        let ranges = device.activeFormat.videoSupportedFrameRateRanges
        guard let range = ranges.first(where: { $0.minFrameRate <= wanted + 0.1 && $0.maxFrameRate >= wanted - 0.1 })
        else { return }
        let duration = range.maxFrameRate <= wanted + 0.1 ? range.minFrameDuration
            : range.minFrameRate >= wanted - 0.1 ? range.maxFrameDuration
            : CMTime(value: 1, timescale: CMTimeScale(wanted))
        withDevice {
            $0.activeVideoMinFrameDuration = duration
            $0.activeVideoMaxFrameDuration = duration
        }
        log.notice("Frame rate: \(1 / duration.seconds)")
    }

    func flipCamera() {
        usingFrontCamera.toggle()
        reconnect()
    }

    #if targetEnvironment(macCatalyst)
    func useMacCamera(_ id: String) {
        guard id != macCameraID else { return }
        UserDefaults.standard.set(id, forKey: Self.macCameraKey)
        reconnect()
    }

    /// An iPhone comes and goes as it is picked up, locked or carried off.
    private func watchMacCameras() {
        guard watchers.isEmpty else { return }
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            NotificationCenter.default.publisher(for: name)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    MainActor.assumeIsolated { self?.macCamerasChanged() }
                }
                .store(in: &watchers)
        }
    }

    private func macCamerasChanged() {
        macCameras = Self.findMacCameras()
        if case .unavailable = state {
            if !macCameras.isEmpty { Task { await start() } }
        } else if state == .running, Self.preferred(in: macCameras)?.uniqueID != macCameraID {
            reconnect()
        }
    }
    #endif

    func use(_ lens: Lens?) {
        guard lens != self.lens else { return }
        self.lens = lens
        reconnect()
    }

    private func reconnect() {
        torchLevel = 0
        leaveLightOff = false
        manualFocus = nil
        session.beginConfiguration()
        session.inputs.forEach(session.removeInput)
        session.commitConfiguration()
        _ = configure()
        zoom = 1
    }

    private func steadyLinesChanged() {
        let on = steadyLines
        steadyFlag.withLock { $0 = on }
        let steadier = steadier
        queue.async { steadier.reset() }
        applyStabilisation()
    }

    // MARK: - Configuration

    private func configure() -> Bool {
        let position: AVCaptureDevice.Position = usingFrontCamera ? .front : .back

        #if targetEnvironment(macCatalyst)
        watchMacCameras()
        macCameras = Self.findMacCameras()
        log.notice("Cameras found: \(self.macCameras.count)")
        let chosen = Self.preferred(in: macCameras) ?? AVCaptureDevice.default(for: .video)
        macCameraID = chosen?.uniqueID
        #else
        let front = Self.camera(at: .front), back = Self.camera(at: .back)
        hasMultipleCameras = front != nil && back != nil && front != back
        lenses = Lens.allCases.filter {
            AVCaptureDevice.default($0.type, for: .video, position: .back) != nil
        }
        var chosen = Self.camera(at: position)
        if !usingFrontCamera, let lens,
           let picked = AVCaptureDevice.default(lens.type, for: .video, position: .back) {
            chosen = picked
        }
        #endif

        guard let device = chosen,
              let input = try? AVCaptureDeviceInput(device: device) else { return false }

        self.device = device

        session.beginConfiguration()
        // Not every camera supports 4K, and an unsupported preset raises.
        session.sessionPreset = .high

        if session.canAddInput(input) { session.addInput(input) } else {
            session.commitConfiguration(); return false
        }

        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(output) { session.addOutput(output) }
        if session.canAddOutput(photoOutput) { session.addOutput(photoOutput) }

        session.commitConfiguration()

        let includesUltraWide = device.constituentDevices.contains { $0.deviceType == .builtInUltraWideCamera }
        baseZoom = includesUltraWide
            ? Double(truncating: device.virtualDeviceSwitchOverVideoZoomFactors.first ?? 1) : 1
        updateMaxZoom()
        #if !targetEnvironment(macCatalyst)
        if session.isMultitaskingCameraAccessSupported {
            session.isMultitaskingCameraAccessEnabled = true
        }
        worksInBackground = session.isMultitaskingCameraAccessEnabled
        #endif
        torchAvailable = device.hasTorch
        supports4K = device.formats.contains(where: Self.is4K)

        if highQuality { reconfigureQuality() }
        applyFrameRate()
        applyStabilisation()
        applyRotation()
        zoom = min(zoom, maxZoom)
        return true
    }

    /// Finds a camera, preferring `position` but never insisting on it.
    ///
    /// Multi-lens types do not exist on macOS, and external and Continuity
    /// cameras do, so each is only requested where it can occur.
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

    #if targetEnvironment(macCatalyst)
    private static let macCameraKey = "macCamera"

    private static func findMacCameras() -> [AVCaptureDevice] {
        let found = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
            mediaType: .video, position: .unspecified).devices
        // Desk View looks down at the desk in front of the Mac. It is not
        // found by itself, only through the iPhone it belongs to.
        var all: [AVCaptureDevice] = []
        for device in found.flatMap({ [$0, $0.companionDeskViewCamera].compactMap { $0 } })
        where !all.contains(where: { $0.uniqueID == device.uniqueID }) {
            all.append(device)
        }
        return all
    }

    /// The camera picked last time, or the first one while that is away.
    private static func preferred(in cameras: [AVCaptureDevice]) -> AVCaptureDevice? {
        let id = UserDefaults.standard.string(forKey: macCameraKey)
        return cameras.first { $0.uniqueID == id } ?? cameras.first
    }
    #endif

    private static func is4K(_ format: AVCaptureDevice.Format) -> Bool {
        CMVideoFormatDescriptionGetDimensions(format.formatDescription).width == 3840
            && format.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= 30 && $0.maxFrameRate >= 29.9 }
    }

    private func reconfigureQuality() {
        guard let device else { return }
        if highQuality, let format = device.formats.first(where: Self.is4K) {
            withDevice { $0.activeFormat = format }
        } else {
            withDevice {
                $0.activeVideoMinFrameDuration = .invalid
                $0.activeVideoMaxFrameDuration = .invalid
            }
            session.beginConfiguration()
            session.sessionPreset = .high
            session.commitConfiguration()
        }
        applyFrameRate()
        updateMaxZoom()
        zoom = min(zoom, maxZoom)
        applyStabilisation()
        applyRotation()
    }

    /// The sensor delivers landscape frames; without this the picture is
    /// sideways when the phone is held upright.
    func setOrientation(_ orientation: UIInterfaceOrientation) {
        #if !targetEnvironment(macCatalyst)
        self.orientation = orientation
        applyRotation()
        #endif
    }

    #if !targetEnvironment(macCatalyst)
    /// Cameras are not all fitted the same way round, the front one on an
    /// iPhone 17 for one, so iOS is asked where it can say.
    private func angle(for camera: AVCaptureDevice) -> CGFloat {
        if #available(iOS 27.0, *), let held = AVCaptureVideoOrientation(rawValue: orientation.rawValue) {
            return AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: nil)
                .videoRotationAngleRelative(toDeviceOrientation: held)
        }
        if let known = angleBeforeiOS27(for: camera) { return known }
        switch orientation {
        case .portraitUpsideDown: return 270
        case .landscapeRight:     return camera.position == .front ? 180 : 0
        case .landscapeLeft:      return camera.position == .front ? 0 : 180
        default:                  return 90
        }
    }

    /// Older versions tell only how far to turn the picture for a view on the
    /// screen, and may take a moment to notice that the screen has turned.
    private func angleBeforeiOS27(for camera: AVCaptureDevice) -> CGFloat? {
        guard let view = UIApplication.shared.mainScene?.windows.first?.rootViewController?.view,
              view.window != nil else { return nil }
        if turning?.device != camera || turning?.previewLayer != view.layer {
            let new = AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: view.layer)
            turning = new
            turningWatch = new.observe(\.videoRotationAngleForHorizonLevelPreview) { [weak self] _, _ in
                Task { @MainActor in self?.applyRotation() }
            }
        }
        return turning?.videoRotationAngleForHorizonLevelPreview
    }
    #endif

    private func applyRotation() {
        #if !targetEnvironment(macCatalyst)
        if let device { rotationAngle = angle(for: device) }
        #endif
        for connection in [output.connection(with: .video), photoOutput.connection(with: .video)] {
            guard let connection,
                  connection.isVideoRotationAngleSupported(rotationAngle) else { continue }
            connection.videoRotationAngle = rotationAngle
        }
    }

    /// Takes a still, which holds far more detail than a frame of video.
    func captureStill() async -> CIImage? {
        guard state == .running, stillDelegate == nil, let device,
              photoOutput.connection(with: .video)?.isActive == true else { return nil }

        // The largest size of the same shape as the live picture, so that the
        // view does not jump, and small enough to pan smoothly.
        let live = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
        let shape = Double(live.width) / Double(live.height)
        let size = device.activeFormat.supportedMaxPhotoDimensions
            .filter { abs(Double($0.width) / Double($0.height) - shape) < 0.02 }
            .filter { Int($0.width) * Int($0.height) <= 13_000_000 }
            .max { $0.width < $1.width }

        let part = closeup
        let settings = AVCapturePhotoSettings()
        if let size {
            photoOutput.maxPhotoDimensions = size
            settings.maxPhotoDimensions = size
        }
        #if !targetEnvironment(macCatalyst)
        if #available(iOS 18.0, *), photoOutput.isShutterSoundSuppressionSupported {
            settings.isShutterSoundSuppressionEnabled = true
        }
        #endif

        let data: Data? = await withCheckedContinuation { continuation in
            let delegate = StillDelegate { continuation.resume(returning: $0) }
            stillDelegate = delegate
            photoOutput.capturePhoto(with: settings, delegate: delegate)
        }
        stillDelegate = nil
        return data.flatMap { CIImage(data: $0, options: [.applyOrientationProperty: true]) }.map(part.cut)
    }

    /// iOS turns the light off, and may reset zoom, while the app is away.
    func resumeAfterBackground() {
        torchLevel = 0
        leaveLightOff = false
        applyZoom()
    }

    // MARK: - Controls

    /// The zoom slider under the Camera Control, on iPhones that have one.
    /// Kept untyped because iOS 17 does not know the type.
    private var zoomControl: AnyObject?

    private func addCameraControl() {
        #if !targetEnvironment(macCatalyst)
        guard #available(iOS 18.0, *), session.supportsControls else { return }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.controls.forEach(session.removeControl)
        zoomControl = nil
        guard maxZoom > 1 else { return }
        let slider = AVCaptureSlider(L("Zoom"), symbolName: "plus.magnifyingglass", in: 1...Float(maxZoom))
        slider.setActionQueue(.main) { [weak self] value in
            MainActor.assumeIsolated { self?.zoom = Double(value) }
        }
        guard session.canAddControl(slider) else { return }
        // Without a delegate the system ignores the controls.
        session.setControlsDelegate(self, queue: .main)
        session.addControl(slider)
        zoomControl = slider
        showZoomOnControl()
        #endif
    }

    /// Keeps the slider where a pinch or a button has put the zoom.
    private func showZoomOnControl() {
        #if !targetEnvironment(macCatalyst)
        guard #available(iOS 18.0, *), let slider = zoomControl as? AVCaptureSlider else { return }
        let value = Float(min(max(zoom, 1), maxZoom))
        if abs(slider.value - value) > 0.01 { slider.value = value }
        #endif
    }

    /// Zooms in on one place in the picture, 0...1 from its top left as shown.
    /// The camera's own zoom stays as it is, and is only undone at the end.
    func zoom(to new: Double, at shown: CGPoint) {
        let total = min(max(new, 1), maxZoom)
        let p = usingFrontCamera ? CGPoint(x: 1 - shown.x, y: shown.y) : shown
        setCloseup(total / lensZoom, at: p)
        zoom = total
    }

    private func setCloseup(_ scale: Double, at p: CGPoint) {
        closeup.zoom(to: scale, at: p)
        let now = closeup
        cutting.withLock { $0 = now }
    }

    private func applyZoom() {
        // Buttons and sliders go on from the place that was zoomed in on.
        if closeup.scale > 1 { setCloseup(zoom / lensZoom, at: CGPoint(x: 0.5, y: 0.5)) }
        lensZoom = max(zoom / closeup.scale, 1)
        withDevice {
            $0.videoZoomFactor = max(1, min(lensZoom * baseZoom, $0.activeFormat.videoMaxZoomFactor))
        }
    }

    /// Cameras report limits far beyond what is worth looking at.
    private func updateMaxZoom() {
        guard let device else { return }
        maxZoom = max(1, min(Double(device.activeFormat.videoMaxZoomFactor) / baseZoom, 30))
    }

    private func applyTorch() { setTorch(torchLevel) }

    /// Turns the light on by itself in the dark, for as long as this runs.
    func lightInTheDark() async {
        leaveLightOff = false
        var dark = 0
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            guard state == .running, !asleep, framesWanted.withLock({ $0 }), torchLevel <= 0.01,
                  let device, device.hasTorch, device.isTorchAvailable, let light = Self.light(on: device)
            else { dark = 0; continue }
            // Once it has been bright again, the next dark place is a new one.
            if light > 6 { leaveLightOff = false }
            // More than a moment, so that a passing hand does not count.
            dark = light < Self.darkBelow ? dark + 1 : 0
            if dark >= 3, !leaveLightOff { torchLevel = 0.7; dark = 0 }
        }
    }

    /// About what a room lit by one weak lamp measures. Daylight indoors is
    /// near 8, a lit room in the evening near 5, and candle light near 3.
    private static let darkBelow = 3.5

    /// How bright the view is, in photographers' exposure values: one more is
    /// twice the light. Worked out from how hard the camera is trying, less
    /// what it still falls short by.
    private static func light(on device: AVCaptureDevice) -> Double? {
        let time = device.exposureDuration.seconds, iso = Double(device.iso), aperture = Double(device.lensAperture)
        guard time > 0, iso > 0, aperture > 0 else { return nil }
        return log2(aperture * aperture / time * 100 / iso) + min(Double(device.exposureTargetOffset), 0)
    }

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

    /// Focuses at a point in the picture as shown, 0...1 from its top left.
    func focus(at shown: CGPoint) {
        manualFocus = nil
        // Points of interest are in the sensor's unrotated coordinates.
        let seen = closeup.whole(CGPoint(x: usingFrontCamera ? 1 - shown.x : shown.x, y: shown.y))
        let x = seen.x, y = seen.y
        let point: CGPoint
        switch rotationAngle {
        case 90:  point = CGPoint(x: y, y: 1 - x)
        case 180: point = CGPoint(x: 1 - x, y: 1 - y)
        case 270: point = CGPoint(x: 1 - y, y: x)
        default:  point = CGPoint(x: x, y: y)
        }
        // Continuous, so focus keeps following as the phone moves.
        withDevice {
            if $0.isFocusPointOfInterestSupported { $0.focusPointOfInterest = point }
            if $0.isFocusModeSupported(.continuousAutoFocus) { $0.focusMode = .continuousAutoFocus }
            if $0.isExposurePointOfInterestSupported { $0.exposurePointOfInterest = point }
            if $0.isExposureModeSupported(.continuousAutoExposure) { $0.exposureMode = .continuousAutoExposure }
        }
    }

    func lockFocus() {
        withDevice {
            if $0.isFocusModeSupported(.locked) { $0.focusMode = .locked }
            if $0.isExposureModeSupported(.locked) { $0.exposureMode = .locked }
        }
    }

    private func applyManualFocus() {
        guard let manualFocus else {
            withDevice {
                if $0.isFocusModeSupported(.continuousAutoFocus) { $0.focusMode = .continuousAutoFocus }
            }
            return
        }
        withDevice {
            guard $0.isLockingFocusWithCustomLensPositionSupported else { return }
            $0.setFocusModeLocked(lensPosition: Float(manualFocus))
        }
    }

    /// Left to choose for itself, iOS picks a kind meant for recording, which
    /// held the picture back by a second and a half.
    private func applyStabilisation() {
        guard let connection = output.connection(with: .video), connection.isVideoStabilizationSupported,
              let format = device?.activeFormat else { return }
        var quick: [AVCaptureVideoStabilizationMode] = [.previewOptimized]
        #if !targetEnvironment(macCatalyst)
        if #available(iOS 26.0, *) { quick.append(.lowLatency) }
        #endif
        let mode = quick.first(where: format.isVideoStabilizationModeSupported) ?? .off
        connection.preferredVideoStabilizationMode = stabilise && !steadyLines ? mode : .off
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

#if !targetEnvironment(macCatalyst)
@available(iOS 18.0, *)
extension CameraController: AVCaptureSessionControlsDelegate {
    nonisolated func sessionControlsDidBecomeActive(_ session: AVCaptureSession) {}
    nonisolated func sessionControlsWillEnterFullscreenAppearance(_ session: AVCaptureSession) {}
    nonisolated func sessionControlsWillExitFullscreenAppearance(_ session: AVCaptureSession) {}
    nonisolated func sessionControlsDidBecomeInactive(_ session: AVCaptureSession) {}
}
#endif

// MARK: - Stills

private final class StillDelegate: NSObject, AVCapturePhotoCaptureDelegate {
    private var data: Data?
    private let done: (Data?) -> Void
    init(done: @escaping (Data?) -> Void) { self.done = done }

    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        data = error == nil ? photo.fileDataRepresentation() : nil
    }

    // Always the last call, on failure as well.
    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
                     error: Error?) {
        done(data)
    }
}

// MARK: - Frames

extension CameraController: AVCaptureVideoDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard framesWanted.withLock({ $0 }),
              let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        var image = CIImage(cvPixelBuffer: buffer)
        if steadyFlag.withLock({ $0 }) { image = steadier.steady(image) }
        let shown = cutting.withLock { $0 }.cut(image)
        Task { @MainActor [weak self] in 
            guard let self else { return }
            if self.frame == nil { self.log.notice("First frame: \(Int(shown.extent.width))x\(Int(shown.extent.height))") }
            self.frame = shown
        }
    }
}
