import AVKit
import CoreImage
import SwiftUI

/// Keeps the picture on screen in a small window while another app is used,
/// for instance to type in a serial number.
///
/// iOS stops the camera for most apps in the background, so there the window
/// holds the last picture; where iOS allows it, the window stays live.
@MainActor
final class FloatingPicture: NSObject, ObservableObject {
    static var isSupported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }

    let layer = AVSampleBufferDisplayLayer()
    @Published private(set) var isActive = false
    private var controller: AVPictureInPictureController?
    private var pool: CVPixelBufferPool?
    private var poolSize = CGSize.zero

    override init() {
        super.init()
        layer.videoGravity = .resizeAspect
    }

    func toggle(showing image: CIImage) {
        if isActive { controller?.stopPictureInPicture(); return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        if controller == nil {
            let source = AVPictureInPictureController.ContentSource(
                sampleBufferDisplayLayer: layer, playbackDelegate: self)
            controller = AVPictureInPictureController(contentSource: source)
            controller?.delegate = self
            controller?.requiresLinearPlayback = true
        }
        show(image)
        Task {
            // The window can open only once the layer has a picture.
            for _ in 0..<20 where controller?.isPictureInPicturePossible != true {
                try? await Task.sleep(for: .milliseconds(50))
            }
            controller?.startPictureInPicture()
        }
    }

    func show(_ image: CIImage) {
        let scale = min(1, 1280 / max(image.extent.width, image.extent.height))
        let small = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let size = CGSize(width: floor(small.extent.width / 2) * 2, height: floor(small.extent.height / 2) * 2)
        guard size.width > 1, size.height > 1 else { return }
        if pool == nil || poolSize != size {
            poolSize = size
            CVPixelBufferPoolCreate(nil, nil, [
                kCVPixelBufferWidthKey: Int(size.width), kCVPixelBufferHeightKey: Int(size.height),
                kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
                kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary
            ] as CFDictionary, &pool)
        }
        var buffer: CVPixelBuffer?
        guard let pool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
              let buffer else { return }
        FilterEngine.context.render(
            small.transformed(by: CGAffineTransform(translationX: -small.extent.minX, y: -small.extent.minY)),
            to: buffer)
        guard let format = try? CMVideoFormatDescription(imageBuffer: buffer),
              let sample = try? CMSampleBuffer(
                imageBuffer: buffer, formatDescription: format,
                sampleTiming: CMSampleTimingInfo(
                    duration: .invalid,
                    presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
                    decodeTimeStamp: .invalid)) else { return }
        if let first = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) as? [NSMutableDictionary] {
            first.first?[kCMSampleAttachmentKey_DisplayImmediately] = true
        }
        if layer.sampleBufferRenderer.status == .failed { layer.sampleBufferRenderer.flush() }
        layer.sampleBufferRenderer.enqueue(sample)
    }
}

extension FloatingPicture: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ c: AVPictureInPictureController) {
        Task { @MainActor in isActive = true }
    }
    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) {
        Task { @MainActor in isActive = false }
    }
}

// A picture has nothing to play, so these say it is playing and never ends.
extension FloatingPicture: AVPictureInPictureSampleBufferPlaybackDelegate {
    nonisolated func pictureInPictureController(_ c: AVPictureInPictureController, setPlaying playing: Bool) {}
    nonisolated func pictureInPictureControllerTimeRangeForPlayback(_ c: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }
    nonisolated func pictureInPictureControllerIsPlaybackPaused(_ c: AVPictureInPictureController) -> Bool { false }
    nonisolated func pictureInPictureController(_ c: AVPictureInPictureController,
                                                didTransitionToRenderSize size: CMVideoDimensions) {}
    nonisolated func pictureInPictureController(_ c: AVPictureInPictureController, skipByInterval interval: CMTime,
                                                completion: @escaping () -> Void) { completion() }
}

/// The layer must be in the window for the floating window to open.
struct FloatingPictureHost: UIViewRepresentable {
    let layer: AVSampleBufferDisplayLayer

    final class HostView: UIView {
        var hosted: CALayer?
        override func layoutSubviews() {
            super.layoutSubviews()
            hosted?.frame = bounds
        }
    }

    func makeUIView(context: Context) -> HostView {
        let view = HostView()
        view.hosted = layer
        view.layer.addSublayer(layer)
        return view
    }
    func updateUIView(_ view: HostView, context: Context) {}
}
