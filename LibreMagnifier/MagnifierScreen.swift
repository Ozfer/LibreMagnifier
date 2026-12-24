import CoreImage
import Photos
import PhotosUI
import SwiftUI

struct MagnifierScreen: View {
    @StateObject private var camera = CameraController()
    @StateObject private var reader = TextReader()
    @StateObject private var settings = AppSettings()

    @State private var frozen: CIImage?
    @State private var frozenScale: CGFloat = 1
    @State private var frozenOffset: CGSize = .zero
    @State private var accumulatedOffset: CGSize = .zero

    @State private var showLargeText = false
    @State private var showSettings = false
    @State private var showFilters = false
    @State private var photoItem: PhotosPickerItem?
    @State private var colourName: String?
    @State private var toast: String?

    private var displayed: CIImage? { frozen ?? camera.frame }
    private var isFrozen: Bool { frozen != nil }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            canvas

            if settings.readingGuide {
                ReadingGuide(position: $settings.guidePosition)
            }

            if case .unavailable(let message) = camera.state, frozen == nil {
                unavailableNotice(message)
            }

            VStack {
                topBar
                    .frame(maxWidth: .infinity)
                Spacer()
                VStack(spacing: 10) {
                    if let colourName { colourChip(colourName) }
                    if showFilters { filterStrip }
                    if settings.showControls { controls }
                }
                .frame(maxWidth: 560)
                .padding(.top, 10)
                .padding(.bottom, 4)
                .background(
                    LinearGradient(
                        colors: [.black.opacity(0), .black.opacity(0.8)],
                        startPoint: .top, endPoint: .bottom)
                    // Bleed past the parent's padding so the scrim reaches the
                    // screen edges instead of reading as a floating panel.
                    .padding(.horizontal, -14)
                    .padding(.bottom, -40)
                    .allowsHitTesting(false)
                )
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 10)

            if let toast { toastView(toast) }
        }
        .task { await camera.start() }
        .onDisappear { camera.stop() }
        .onChange(of: settings.stabilise) { _, new in camera.stabilise = new }
        .onChange(of: settings.highQuality) { _, new in camera.highQuality = new }
        .onChange(of: photoItem) { _, item in Task { await load(item) } }
        .sheet(isPresented: $showLargeText) { LargeTextSheet(reader: reader) }
        .sheet(isPresented: $showSettings) {
            SettingsSheet(settings: settings, camera: camera)
        }
    }

    // MARK: - Canvas

    private var canvas: some View {
        ImageCanvas(
            image: displayed,
            filter: settings.filter,
            brightness: settings.brightness,
            contrast: settings.contrast,
            orientation: camera.usingFrontCamera ? .upMirrored : .up
        )
        .scaleEffect(isFrozen ? frozenScale : 1)
        .offset(isFrozen ? frozenOffset : .zero)
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .gesture(magnifyGesture)
        .simultaneousGesture(isFrozen ? panGesture : nil)
        .onTapGesture { location in handleTap(at: location) }
        .accessibilityLabel(isFrozen ? "Frozen image" : "Live magnifier")
        .accessibilityHint("Double tap with two fingers to freeze or unfreeze.")
    }

    private var magnifyGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                if isFrozen {
                    frozenScale = min(max(value.magnification, 1), 12)
                } else {
                    camera.zoom = min(max(camera.zoom * value.magnification, 1), camera.maxZoom)
                }
            }
    }

    private var panGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                frozenOffset = CGSize(
                    width: accumulatedOffset.width + value.translation.width,
                    height: accumulatedOffset.height + value.translation.height)
            }
            .onEnded { _ in accumulatedOffset = frozenOffset }
    }

    private func handleTap(at location: CGPoint) {
        if isFrozen, let image = frozen {
            let point = CGPoint(
                x: image.extent.midX, y: image.extent.midY)
            colourName = ColourIdentifier.describe(image, at: point)
            UIAccessibility.post(notification: .announcement,
                                 argument: colourName ?? "")
            Task {
                try? await Task.sleep(for: .seconds(4))
                colourName = nil
            }
        } else {
            camera.focus(at: CGPoint(x: 0.5, y: 0.5))
            flash("Focusing")
        }
    }

    // MARK: - Bars

    private var topBar: some View {
        HStack(spacing: 12) {
            iconButton("gearshape.fill", "Settings") { showSettings = true }

            PhotosPicker(selection: $photoItem, matching: .images) {
                Image(systemName: "photo.on.rectangle")
                    .font(.system(size: 19, weight: .semibold))
                    .frame(width: 46, height: 46)
                    .foregroundStyle(.white)
                    .background(Color(white: 0.17), in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.22), lineWidth: 1))
            }
            .accessibilityLabel("Magnify a photo")

            Spacer()

            if camera.torchAvailable {
                torchSlider
            }
        }
        .frame(maxWidth: 560)
        .padding(.top, 12)
    }

    private var torchSlider: some View {
        HStack(spacing: 8) {
            Image(systemName: camera.torchLevel > 0.01 ? "flashlight.on.fill" : "flashlight.off.fill")
                .font(.system(size: 17, weight: .semibold))
                .onTapGesture { camera.torchLevel = camera.torchLevel > 0.01 ? 0 : 1 }
                .accessibilityLabel("Light")
            Slider(value: $camera.torchLevel, in: 0...1)
                .frame(width: 118)
                .accessibilityLabel("Light brightness")
        }
        .padding(.horizontal, 14)
        .frame(height: 46)
        .foregroundStyle(.white)
        .background(Color(white: 0.17), in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.22), lineWidth: 1))
    }

    private var filterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(MagnifierFilter.allCases) { f in
                    Button {
                        settings.filter = f
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: f.symbol).font(.system(size: 17))
                            Text(f.label).font(.system(size: 10, weight: .medium))
                                .lineLimit(1)
                        }
                        .frame(width: 74, height: 54)
                        .background(
                            settings.filter == f ? Color.accentColor : Color(white: 0.17),
                            in: RoundedRectangle(cornerRadius: 11))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11)
                                .stroke(.white.opacity(0.22), lineWidth: 1))
                        .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(f.label)
                    .accessibilityAddTraits(settings.filter == f ? .isSelected : [])
                }
            }
            .padding(.horizontal, 2)
        }
        .frame(height: 60)
        .padding(.bottom, 6)
    }

    private var controls: some View {
        VStack(spacing: 12) {
            if !isFrozen {
                zoomSlider
            }

            HStack(spacing: 10) {
                iconButton("camera.filters", "Filters", active: showFilters) {
                    withAnimation(.easeOut(duration: 0.18)) { showFilters.toggle() }
                }

                iconButton(isFrozen ? "play.fill" : "pause.fill",
                           isFrozen ? "Resume" : "Freeze") { toggleFreeze() }

                if isFrozen {
                    iconButton("text.bubble.fill", "Read aloud") { Task { await readAloud() } }
                    iconButton("square.and.arrow.down", "Save") { save() }
                } else {
                    iconButton("camera.rotate.fill", "Switch camera") { camera.flipCamera() }
                    iconButton("lock.fill", "Lock focus") {
                        camera.lockFocus(); flash("Focus locked")
                    }
                }
            }
        }
    }

    private var zoomSlider: some View {
        HStack(spacing: 10) {
            Text("1×").font(.system(size: 12, weight: .semibold)).monospacedDigit()
            Slider(value: $camera.zoom, in: 1...max(camera.maxZoom, 2))
                .accessibilityLabel("Zoom")
                .accessibilityValue(String(format: "%.1f times", camera.zoom))
            Text(String(format: "%.0f×", camera.maxZoom))
                .font(.system(size: 12, weight: .semibold)).monospacedDigit()
        }
        .padding(.horizontal, 16)
        .frame(height: 46)
        .foregroundStyle(.white)
        .background(Color(white: 0.17), in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.22), lineWidth: 1))
    }

    // MARK: - Pieces

    private func iconButton(
        _ symbol: String, _ label: String,
        active: Bool = false, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .semibold))
                .frame(width: 54, height: 54)
                .foregroundStyle(.white)
                .background(active ? Color.accentColor : Color(white: 0.17), in: Circle())
                .overlay(Circle().stroke(.white.opacity(0.22), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func colourChip(_ name: String) -> some View {
        Text(name)
            .font(.system(size: 17, weight: .semibold))
            .padding(.horizontal, 18).padding(.vertical, 10)
            .foregroundStyle(.white)
            .background(Color(white: 0.17), in: Capsule())
            .padding(.bottom, 8)
            .transition(.opacity)
    }

    private func toastView(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 15, weight: .medium))
            .padding(.horizontal, 16).padding(.vertical, 9)
            .foregroundStyle(.white)
            .background(Color(white: 0.17), in: Capsule())
            .transition(.opacity)
    }

    private func unavailableNotice(_ message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "camera.metering.unknown")
                .font(.system(size: 42, weight: .light))
            Text(message)
                .font(.system(size: 16))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)
        }
        .foregroundStyle(.secondary)
    }

    // MARK: - Actions

    private func toggleFreeze() {
        if isFrozen {
            frozen = nil
            frozenScale = 1
            frozenOffset = .zero
            accumulatedOffset = .zero
            reader.clear()
        } else {
            frozen = camera.frame
            flash(frozen == nil ? "Nothing to freeze" : "Frozen")
        }
    }

    private func readAloud() async {
        guard let image = frozen else { return }
        if reader.isSpeaking { reader.stopSpeaking(); return }
        await reader.recognise(in: FilterEngine.apply(
            settings.filter, to: image,
            brightness: settings.brightness, contrast: settings.contrast))
        if reader.recognisedText.isEmpty {
            flash("No text found")
        } else {
            showLargeText = true
            reader.speak()
        }
    }

    private func save() {
        guard let image = frozen,
              let cg = FilterEngine.context.createCGImage(image, from: image.extent)
        else { return }

        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                Task { @MainActor in flash("Photos access is off") }
                return
            }
            PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset()
                    .addResource(with: .photo,
                                 data: UIImage(cgImage: cg).jpegData(compressionQuality: 0.95)!,
                                 options: nil)
            } completionHandler: { ok, _ in
                Task { @MainActor in flash(ok ? "Saved to Photos" : "Could not save") }
            }
        }
    }

    private func load(_ item: PhotosPickerItem?) async {
        guard let item,
              let data = try? await item.loadTransferable(type: Data.self),
              let image = CIImage(data: data)
        else { return }
        frozen = image
        frozenScale = 1
        frozenOffset = .zero
        accumulatedOffset = .zero
        flash("Photo loaded — pinch to magnify")
    }

    private func flash(_ message: String) {
        withAnimation { toast = message }
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation { toast = nil }
        }
    }
}
