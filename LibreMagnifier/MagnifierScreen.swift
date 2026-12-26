import AVFoundation
import CoreImage
import Photos
import PhotosUI
import Combine
import SwiftUI

struct MagnifierScreen: View {
    @StateObject private var camera = CameraController()
    @StateObject private var reader = TextReader()
    @StateObject private var settings = AppSettings()
    @StateObject private var history = ReadingHistory()

    // Frozen frames. Several magnifiers let you hold only one; holding a few
    // means you can photograph both sides of a label and compare them.
    @State private var shots: [CIImage] = []
    @State private var shotIndex = 0
    @State private var frozenScale: CGFloat = 1
    @State private var canvasSize = CGSize.zero
    @State private var frozenOffset: CGSize = .zero
    @State private var accumulatedOffset: CGSize = .zero
    @State private var rotation: Angle = .zero
    @State private var pinchStart: CGFloat?

    @State private var showLargeText = false
    @State private var showSettings = false
    @State private var showFilters = false
    @State private var showHistory = false
    @State private var shareItems: [Any]?
    @State private var photoItem: PhotosPickerItem?
    @State private var colourName: String?
    @State private var toast: String?
    @State private var thumbnail: CIImage?
    @State private var finding = false
    @ObservedObject private var language = AppLanguage.shared
    @State private var showStraighten = false
    @State private var showDescribe = false
    @StateObject private var finder = TextFinder()
    @StateObject private var dates = DateFinder()
    @StateObject private var places = PlaceFinder()
    @StateObject private var codes = CodeReader()
    @StateObject private var roundLabel = RoundLabel()
    /// Drawing a box round the part to be read.
    @State private var marking = false
    /// Pages of a file are first shown whole, unlike what the camera saw.
    @State private var fromFile = false
    @State private var opening: Task<Void, Never>?
    @State private var seeking = Seeking.nothing
    @State private var showLenses = false
    /// Turned on by hand just now, rather than by the app as it opened.
    @State private var voiceAskedFor = false
    @StateObject private var upright = Upright()
    @StateObject private var floating = FloatingPicture()
    @FocusState private var findFocused: Bool
    @State private var screenLight = false
    @State private var brightnessBefore: CGFloat?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var heightClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage("readerSize") private var readerSize: Double = 34

    @StateObject private var live = LiveReader()
    @StateObject private var voice = VoiceCommands()
    @StateObject private var watch = WatchLink()
    @ObservedObject private var tv = TVScreen.shared

    /// One of these at a time. Codes, pointing and voice commands are apart from
    /// them and from each other.
    private enum Seeking { case nothing, date, place, live }

    private var readsCodes: Bool { settings.readCodes && settings.codesOn && !settings.simpleMode }
    /// Waits while a picture is held or everything is being read aloud.
    private var followsFinger: Bool {
        settings.pointAtWords && settings.pointingOn && !settings.simpleMode && !isFrozen && seeking != .live
    }
    private var wantsVoice: Bool {
        settings.voiceCommands && settings.voiceOn && !settings.simpleMode && VoiceCommands.isPossible
    }

    private var frozen: CIImage? { shots.indices.contains(shotIndex) ? shots[shotIndex] : nil }
    private var isFrozen: Bool { !shots.isEmpty }
    private var displayed: CIImage? { frozen ?? camera.frame }
    /// An iPhone held sideways, where height is what there is least of.
    private var sideways: Bool { heightClass == .compact }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            canvas
                .background(FloatingPictureHost(layer: floating.layer).accessibilityHidden(true))
                .background(VolumeButtons(enabled: settings.volumeAction != .off) { toggleFreeze() })

            if screenLight { screenLightBorder }

            if marking {
                MarkPart { box in
                    marking = false
                    Task { await readAloud(only: box) }
                }
                .ignoresSafeArea()
                .accessibilityHidden(true)
                markControls
            }

            if settings.guideButton, settings.readingGuide, !settings.simpleMode {
                ReadingGuide(position: $settings.guidePosition, gap: settings.guideGap)
            }

            if case .unavailable(let message) = camera.state, !isFrozen {
                // Above the buttons, which are taller with large text.
                unavailableNotice(L(message)).padding(.bottom, sideways ? 0 : 260)
            }

            if roundLabel.isActive {
                RoundLabelGuide(label: roundLabel, imageSize: displayed?.extent.size)
                roundLabelControls
            }

            HStack(spacing: 12) {
                VStack {
                    topBar
                        .frame(maxWidth: .infinity)
                    if seeking == .date, dates.showAtTop {
                        DateBanner(found: dates.found).padding(.top, 8)
                    }
                    Spacer()
                    VStack(spacing: 10) {
                        Group {
                            if let colourName { colourChip(colourName) }
                            if seeking == .date, !dates.showAtTop { DateBanner(found: dates.found) }
                            if readsCodes, let code = codes.found {
                                CodeCard(found: code) {
                                    reader.rate = settings.speechRate
                                    reader.speakArbitrary($0)
                                } close: { codes.close() }
                            }
                            if finding { findBar }
                            if showFilters {
                                filterStrip
                                if settings.filter.hasStrength { strengthRow }
                            }
                        }
                        .frame(maxWidth: 560)
                        if settings.simpleMode {
                            if sideways { if isFrozen, shots.count > 1 { shotPager } } else { simpleControls }
                        } else if settings.showControls {
                            controls
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10)
                    .padding(.bottom, 4)
                #if !targetEnvironment(macCatalyst)
                    .background(
                        LinearGradient(
                            colors: [.black.opacity(0), .black.opacity(0.8)],
                            startPoint: .top, endPoint: .bottom)
                        .padding(.horizontal, -14)
                        .padding(.bottom, -40)
                        .allowsHitTesting(false)
                        .opacity(settings.simpleMode && sideways ? 0 : 1)
                    )
                #endif
                }
                if settings.simpleMode, sideways { sideControls }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
            .opacity(roundLabel.isActive || marking ? 0 : 1)
            .allowsHitTesting(!roundLabel.isActive && !marking)
            .accessibilityHidden(roundLabel.isActive || marking)

            if let toast { toastView(toast) }

            // The first time after installing, the system can take half a
            // minute to get its text recognition ready.
            if reader.isWorking || live.isPreparing || (voice.isPreparing && voiceAskedFor) {
                VStack(spacing: 14) {
                    ProgressView().controlSize(.large).tint(.white)
                    Text("Please wait").scaledFont(20, .semibold)
                }
                .padding(26)
                .foregroundStyle(.white)
                .background(Color(white: 0.17), in: RoundedRectangle(cornerRadius: 20))
                .accessibilityElement(children: .combine)
            }

            KeyboardExtras(actions: .shared)
        }
        .task {
            // Left behind if the app was closed while sharing.
            try? FileManager.default.removeItem(at: Self.sharedFile)
            camera.stabilise = settings.stabilise
            camera.highQuality = settings.highQuality
            camera.steadyLines = settings.steadyLines
            reader.rate = settings.speechRate
            await camera.start()
            // A file was opened before the camera was ready.
            if isFrozen { camera.rest() }
            updateOrientation()
        }
        #if !targetEnvironment(macCatalyst)
        // Turned from one side straight to the other, the size stays the same.
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)
            .delay(for: .milliseconds(400), scheduler: DispatchQueue.main)) { _ in updateOrientation() }
        #endif
        .task(id: settings.autoLight) { if settings.autoLight { await camera.lightInTheDark() } }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = settings.keepAwake
            applyLaunchRequest()
            upright.start()
            KeyboardActions.shared.perform = perform
            voice.perform = obey
            voice.isTalking = { reader.isSpeaking || live.isSpeaking }
            watch.perform = obeyWatch
            watch.start()
            // Otherwise it starts below, once the app is in front.
            if UIApplication.shared.applicationState == .active { startVoice() }
        }
        .onReceive(NotificationCenter.default.publisher(for: LaunchRequest.arrived)) { _ in
            applyLaunchRequest()
        }
        .onOpenURL { url in
            if url.isFileURL { open(Incoming(url)); return }
            // From a widget. Both start from a live picture.
            if isFrozen { toggleFreeze() }
            if url.host == "light" { LaunchRequest.set(light: true, zoom: 3) }
        }
        .onDrop(of: [.pdf, .image], isTargeted: nil) { Incoming.dropped($0) { open($0) } }
        .onDisappear {
            upright.stop()
            voice.stop()
            camera.stop()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { camera.resumeAfterBackground() } else { setScreenLight(false) }
            if phase == .background { voice.stop(); live.quiet() }
            if phase == .active { startVoice() }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
            .receive(on: DispatchQueue.main)) { note in
            // A call or Siri takes the microphone, and hands it back.
            let kind = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            if kind == AVAudioSession.InterruptionType.began.rawValue { voice.stop() } else { startVoice() }
        }
        .onChange(of: camera.usingFrontCamera) { _, _ in setScreenLight(false) }
        .onChange(of: typeSize, initial: true) { _, _ in
            settings.textScale = UIFontMetrics(forTextStyle: .body).scaledValue(for: 17) / 17
        }
        .onChange(of: settings.keepAwake) { _, on in
            // A magnifier that dims while you are reading a label is broken.
            UIApplication.shared.isIdleTimerDisabled = on
        }
        .onChange(of: isFrozen) { _, held in
            if held { camera.rest() } else { camera.wake() }
            KeyboardActions.shared.isFrozen = held
            if held, seeking == .live { seek(.live) }
        }
        .onChange(of: isCovered) { _, covered in KeyboardActions.shared.isCovered = covered }
        .onChange(of: findFocused) { _, typing in KeyboardActions.shared.isTyping = typing }
        .onChange(of: settings.stabilise) { _, new in camera.stabilise = new }
        .onChange(of: settings.steadyLines) { _, new in camera.steadyLines = new }
        .onChange(of: settings.highQuality) { _, new in camera.highQuality = new }
        .onChange(of: settings.speechRate, initial: true) { _, new in reader.rate = new; live.rate = new }
        .onChange(of: remoteState, initial: true) { _, new in watch.tell(new) }
        .onChange(of: tvPicture, initial: true) { _, new in if tv.isConnected { tv.picture = new } }
        .onChange(of: tv.isConnected) { _, on in tv.picture = on ? tvPicture : TVPicture() }
        .onChange(of: language.chosen) { _, _ in voice.stop(); startVoice() }
        .onChange(of: wantsVoice) { _, on in if on { startVoice() } else { voice.stop() } }
        .onChange(of: settings.voiceCommands) { _, on in if !on { settings.voiceOn = false } }
        .onChange(of: photoItem) { _, item in Task { await load(item) } }
        .onChange(of: settings.simpleMode) { _, on in if on { simplify() } }
        .onShake(enabled: settings.shakeControls && !settings.simpleMode) {
            withMotion { settings.showControls.toggle() }
            Haptics.tap(settings.haptics)
        }
        .sheet(isPresented: $showLargeText) {
            LargeTextSheet(reader: reader, settings: settings)
        }
        .task(id: finding) {
            while finding, !Task.isCancelled {
                if let image = displayed, await finder.search(image) {
                    Haptics.success(settings.haptics)
                    UIAccessibility.post(notification: .announcement, argument: L("%d found", finder.matches.count))
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        .task(id: seeking) {
            while seeking != .nothing, !Task.isCancelled {
                if let image = displayed {
                    if seeking == .date, await dates.search(image) {
                        Haptics.success(settings.haptics)
                        UIAccessibility.post(notification: .announcement,
                                             argument: dates.found?.text(locale: language.locale) ?? "")
                    } else if seeking == .place, await places.search(image) {
                        Haptics.success(settings.haptics)
                        UIAccessibility.post(notification: .announcement, argument: L("%d found", 1))
                    } else if seeking == .live, !isCovered {
                        await live.read(image)
                    }
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        .task(id: readsCodes) {
            while readsCodes, !Task.isCancelled {
                if !isCovered, let image = displayed, await codes.search(image) {
                    Haptics.success(settings.haptics)
                    UIAccessibility.post(notification: .announcement, argument: codes.found?.site ?? codes.found?.text ?? "")
                }
                // Often enough to seem instant, and easy on the battery.
                try? await Task.sleep(for: .milliseconds(400))
            }
        }
        .task(id: followsFinger) {
            while followsFinger, !Task.isCancelled {
                if !isCovered, let image = displayed, await live.point(image) { Haptics.success(settings.haptics) }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        .onChange(of: readsCodes) { _, on in if !on { codes.stop() } }
        .onChange(of: followsFinger) { _, on in if !on { live.stop() } }
        .onReceive(camera.$frame) { frame in
            if roundLabel.isActive, let frame { roundLabel.add(frame) }
        }
        .onChange(of: settings.guideButton) { _, on in if !on { settings.readingGuide = false } }
        .onChange(of: settings.findDates) { _, on in if !on, seeking == .date { seek(.date) } }
        .onChange(of: settings.readCodes) { _, on in if !on { settings.codesOn = false } }
        .onChange(of: settings.pointAtWords) { _, on in if !on { settings.pointingOn = false } }
        .onChange(of: isCovered) { _, covered in if covered { live.quiet() } }
        .onChange(of: settings.findPlace) { _, on in if !on, seeking == .place { seek(.place) } }
        .task(id: floating.isActive) {
            // Follows the live camera where iOS allows, and new pictures anywhere.
            var last: CIImage?
            while floating.isActive, !Task.isCancelled {
                if let image = displayed, image !== last {
                    last = image
                    floating.show(processed(image))
                }
                try? await Task.sleep(for: .milliseconds(66))
            }
        }
        .fullScreenCover(isPresented: $showStraighten) {
            if let image = frozen {
                StraightenView(image: image) { flat in
                    shots[shotIndex] = flat
                    resetFrozenTransform()
                    frozenScale = zoomFloor
                }
            }
        }
        .sheet(isPresented: $showDescribe) {
            if let image = frozen { DescribeView(image: turned(image), reader: reader) }
        }
        .sheet(isPresented: $showSettings, onDismiss: language.applyWaiting) {
            SettingsSheet(settings: settings, camera: camera, history: history, places: places)
        }
        .sheet(isPresented: $showHistory) {
            HistorySheet(history: history, reader: reader, settings: settings)
        }
        .sheet(isPresented: Binding(
            get: { shareItems != nil },
            set: { if !$0 { shareItems = nil; try? FileManager.default.removeItem(at: Self.sharedFile) } }
        )) {
            if let shareItems { ShareSheet(items: shareItems) }
        }
    }

    // MARK: - Canvas

    private var canvas: some View {
        GeometryReader { geo in
            ImageCanvas(
                image: displayed,
                filter: settings.filter,
                brightness: settings.brightness,
                contrast: settings.contrast,
                strength: settings.filterStrength,
                orientation: camera.usingFrontCamera && !isFrozen ? .upMirrored : .up
            )
            .overlay {
                if let size = displayed?.extent.size {
                    MatchBoxes(matches: outlined, imageSize: size)
                        .scaleEffect(x: camera.usingFrontCamera && !isFrozen ? -1 : 1)
                }
            }
            .rotationEffect(isFrozen ? rotation : .zero)
            .scaleEffect(isFrozen ? frozenScale : 1)
            .offset(isFrozen ? frozenOffset : .zero)
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(magnifyGesture, including: settings.pinchZoom ? .all : .subviews)
            .simultaneousGesture(isFrozen ? panGesture : nil)
            .onTapGesture { location in handleTap(at: location, in: geo.size) }
            .background(ScrollZoom { scrolled(by: $0, at: $1, in: geo.size) }.accessibilityHidden(true))
            .onChange(of: geo.size, initial: true) { _, size in canvasSize = size; updateOrientation() }
        }
        .ignoresSafeArea()
        // Positions in a picture do not swap sides in right-to-left languages.
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityLabel(isFrozen ? L("Image") : L("Camera"))
    }

    private func updateOrientation() {
        camera.setOrientation(UIApplication.shared.mainScene?.interfaceOrientation ?? .portrait)
    }

    private var magnifyGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                // The gesture reports its total since it began, so it applies
                // to the zoom at the start rather than to the latest zoom.
                let start = pinchStart ?? (isFrozen ? frozenScale : camera.zoom)
                pinchStart = start
                if isFrozen {
                    frozenScale = min(max(start * value.magnification, min(zoomFloor, 0.2)), 12)
                } else {
                    camera.zoom = min(max(start * value.magnification, 1), camera.maxZoom)
                }
            }
            .onEnded { _ in pinchStart = nil }
    }

    /// Zooms with the scroll wheel, keeping still what is under the pointer.
    private func scrolled(by times: CGFloat, at place: CGPoint, in view: CGSize) {
        guard !isCovered, let image = displayed else { return }
        guard isFrozen else {
            let p = imagePosition(place, in: view, image: image)
            camera.zoom(to: camera.zoom * times, at: CGPoint(x: min(max(p.x, 0), 1), y: min(max(p.y, 0), 1)))
            return
        }
        let new = min(max(frozenScale * times, min(zoomFloor, 1)), 12), change = new / frozenScale
        let x = place.x - view.width / 2, y = place.y - view.height / 2
        frozenOffset = new <= zoomFloor ? .zero : CGSize(
            width: x - (x - frozenOffset.width) * change, height: y - (y - frozenOffset.height) * change)
        accumulatedOffset = frozenOffset
        frozenScale = new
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

    /// Maps a tap to 0...1 within the image, from its top left, undoing the
    /// pan, zoom and rotation and the cropping that fills the screen.
    private func imagePoint(_ tap: CGPoint, in view: CGSize, image: CIImage) -> CGPoint? {
        let p = imagePosition(tap, in: view, image: image)
        return (0..<1).contains(p.x) && (0..<1).contains(p.y) ? p : nil
    }

    /// The same, also for places outside the picture.
    private func imagePosition(_ tap: CGPoint, in view: CGSize, image: CIImage) -> CGPoint {
        var x = tap.x - view.width / 2, y = tap.y - view.height / 2
        if isFrozen {
            x = (x - frozenOffset.width) / frozenScale
            y = (y - frozenOffset.height) / frozenScale
            let c = cos(-rotation.radians), s = sin(-rotation.radians)
            (x, y) = (x * c - y * s, x * s + y * c)
        }
        let size = image.extent.size
        let fill = max(view.width / size.width, view.height / size.height)
        return CGPoint(x: 0.5 + x / (fill * size.width), y: 0.5 + y / (fill * size.height))
    }

    private func handleTap(at tap: CGPoint, in view: CGSize) {
        guard let image = displayed, let p = imagePoint(tap, in: view, image: image) else { return }
        Haptics.tap(settings.haptics)
        if seeking == .place {
            let mirrored = camera.usingFrontCamera && !isFrozen
            let spot = mirrored ? CGPoint(x: 1 - p.x, y: p.y) : p
            flash(places.save(at: spot) ? L("Place saved") : L("No text found"))
            return
        }
        guard isFrozen else {
            camera.focus(at: p)
            flash(L("Focusing"))
            return
        }
        guard !settings.simpleMode else { return }
        let e = image.extent
        // Core Image counts up from the bottom.
        colourName = ColourIdentifier.describe(image, at: CGPoint(
            x: floor(e.minX + p.x * e.width), y: floor(e.maxY - p.y * e.height)), scale: frozenScale)
        UIAccessibility.post(notification: .announcement, argument: colourName ?? "")
        Task {
            try? await Task.sleep(for: .seconds(4))
            colourName = nil
        }
    }

    // MARK: - Top bar

    private var topBar: AnyView { AnyView(topBarParts) }
    private var topBarParts: some View {
        HStack(spacing: 12) {
            settingsButton

            if !settings.simpleMode {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    labelled("photo.on.rectangle", "Photo", small: true)
                }
                .accessibilityLabel(L("Magnify a photo"))

                if !history.entries.isEmpty {
                    button("clock.arrow.circlepath", "History", small: true) { showHistory = true }
                }
            }

            Spacer()

            if settings.simpleMode {
                // The light is one of the large buttons.
            } else if camera.torchAvailable && settings.showTorch {
                torchSlider
            } else if camera.usingFrontCamera && settings.showTorch && !isFrozen {
                button(screenLight ? "sun.max.fill" : "sun.max", "Screen light",
                       active: screenLight, small: true) { setScreenLight(!screenLight) }
            }
        }
        .padding(.top, 12)
    }

    /// Settings open on a long press when the lock is on, so a setting cannot
    /// be knocked while the phone is being held up to something.
    private var settingsButton: some View {
        Group {
            if settings.settingsLock {
                labelled("gearshape.fill", "Settings", small: true)
                    .onLongPressGesture(minimumDuration: settings.lockDelay) {
                        Haptics.success(settings.haptics)
                        showSettings = true
                    }
                    .onTapGesture {
                        flash(L("Hold to open settings"))
                    }
                    .accessibilityLabel(L("Hold to open settings"))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction(named: L("Settings")) { showSettings = true }
            } else {
                button("gearshape.fill", "Settings", small: true) { showSettings = true }
            }
        }
    }

    private var torchSlider: some View {
        HStack(spacing: 8) {
            Image(systemName: camera.torchLevel > 0.01 ? "flashlight.on.fill" : "flashlight.off.fill")
                .font(.system(size: settings.iconSize * 0.9, weight: .semibold))
                .onTapGesture {
                    camera.torchLevel = camera.torchLevel > 0.01 ? 0 : 1
                    Haptics.tap(settings.haptics)
                }
                .accessibilityLabel(L("Light"))
                .accessibilityAddTraits(camera.torchLevel > 0.01 ? [.isButton, .isSelected] : .isButton)
            Slider(value: $camera.torchLevel, in: 0...1)
                .frame(width: 118)
                .accessibilityLabel(L("Brightness"))
        }
        .padding(.horizontal, 14)
        .frame(height: settings.smallControlSize)
        .foregroundStyle(.white)
        .background(Color(white: 0.17), in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.22), lineWidth: 1))
    }

    /// The front camera has no light, so the screen becomes one: full
    /// brightness, and white all round the picture.
    private var screenLightBorder: some View {
        RoundedRectangle(cornerRadius: 40)
            .inset(by: 45)
            .stroke(.white, lineWidth: 90)
            .background(Rectangle().stroke(.white, lineWidth: 60))
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func setScreenLight(_ on: Bool) {
        guard on != screenLight else { return }
        screenLight = on
        #if !targetEnvironment(macCatalyst)
        if on {
            brightnessBefore = UIScreen.main.brightness
            UIScreen.main.brightness = 1
        } else if let before = brightnessBefore {
            UIScreen.main.brightness = before
            brightnessBefore = nil
        }
        #endif
    }

    // MARK: - Filters

    /// A small copy of the current picture for the filter previews.
    private func updateThumbnail() {
        guard let image = displayed else { thumbnail = nil; return }
        let e = image.extent
        let side = min(e.width, e.height)
        let scale = 200 / side
        let small = image
            .cropped(to: CGRect(x: e.midX - side / 2, y: e.midY - side * 0.35,
                                width: side, height: side * 0.7))
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        thumbnail = FilterEngine.context.createCGImage(small, from: small.extent)
            .map { CIImage(cgImage: $0) }
    }

    private var filterStrip: AnyView { AnyView(filterStripParts) }
    private var filterStripParts: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(groups, id: \.name) { group in
                    HStack(spacing: 8) {
                        ForEach(group.filters) { f in
                            filterChip(f)
                        }
                    }
                    .overlay(alignment: .topLeading) {
                        Text(L(group.name).uppercased())
                            .scaledFont(11, .bold, upTo: 1.3)
                            .lineLimit(1).minimumScaleFactor(0.6)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .background(.black.opacity(0.75), in: Capsule())
                            .offset(y: -17)
                    }
                }
            }
            .padding(.horizontal, 2)
            .padding(.top, 17)
        }
        .frame(height: 90 * settings.scale + 26)
        .padding(.bottom, 6)
        .task {
            while !Task.isCancelled {
                updateThumbnail()
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    private var groups: [(name: String, filters: [MagnifierFilter])] {
        var seen: [String] = []
        for f in MagnifierFilter.allCases where !seen.contains(f.group) { seen.append(f.group) }
        return seen.map { name in
            (name, MagnifierFilter.allCases.filter { $0.group == name })
        }
    }

    private var strengthRow: AnyView { AnyView(strengthRowParts) }
    private var strengthRowParts: some View {
        HStack(spacing: 10) {
            Text("Strength").scaledFont(14, .semibold).lineLimit(1).minimumScaleFactor(0.6)
            Slider(value: $settings.filterStrength, in: 0.1...1).accessibilityLabel(L("Strength"))
        }
        .padding(.horizontal, 14)
        .frame(height: settings.smallControlSize)
        .foregroundStyle(.white)
        .background(Color(white: 0.17), in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.22), lineWidth: 1))
    }

    private var findBar: AnyView { AnyView(findBarParts) }
    private var findBarParts: some View {
        HStack(spacing: 10) {
            TextField(L("Find text"), text: $finder.query)
                .focused($findFocused)
                .submitLabel(.done)
                .autocorrectionDisabled()
                .scaledFont(18, .semibold)
            if !finder.query.isEmpty {
                Text("\(finder.matches.count)")
                    .scaledFont(16, .bold).monospacedDigit()
                    .accessibilityLabel(L("%d found", finder.matches.count))
            }
            stepButton("xmark", "Close") { toggleFind() }
        }
        .padding(.leading, 18)
        .foregroundStyle(.white)
        .background(Color(white: 0.17), in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.22), lineWidth: 1))
        .onAppear { findFocused = true }
    }

    /// What to draw a box round.
    private var outlined: [CGRect] {
        var boxes: [CGRect]
        switch seeking {
        case .date:    boxes = [dates.box].compactMap { $0 }
        case .place:   boxes = [places.match].compactMap { $0 }
        case .live:    boxes = []
        case .nothing: boxes = finding ? finder.matches : []
        }
        if followsFinger, let word = live.pointed { boxes.append(word) }
        if readsCodes, let code = codes.box { boxes.append(code) }
        return boxes
    }

    /// Starts looking for something, or stops when already looking for it.
    private func seek(_ what: Seeking) {
        if seeking == .live || what == .live { live.stop() }
        seeking = seeking == what ? .nothing : what
        dates.stop()
        places.stop()
        if seeking != .nothing, finding { toggleFind() }
        if seeking == .live { flash(L("Read aloud")) }
        if seeking == .place { flash(L("Tap the line where you stopped")) }
    }

    private var extraButtons: AnyView { AnyView(extraButtonsParts) }
    @ViewBuilder private var extraButtonsParts: some View {
        if settings.findDates {
            button("calendar", "Expiry date", active: seeking == .date) { seek(.date) }
        }
        if settings.findPlace {
            button("bookmark.fill", "Find my place", active: seeking == .place) { seek(.place) }
        }
        if settings.guideButton {
            button("ruler.fill", "Reading guide", active: settings.readingGuide) { settings.readingGuide.toggle() }
        }
        if settings.readTables, isFrozen {
            button("tablecells", "Read table") { Task { await readAloud(table: true) } }
        }
        if settings.readCodes {
            button("qrcode.viewfinder", "QR codes", active: settings.codesOn) {
                settings.codesOn.toggle()
                if settings.codesOn { flash(L("Point at a QR code or barcode")) }
            }
        }
        if settings.pointAtWords, !isFrozen {
            button("hand.point.up.left.fill", "Point at words", active: settings.pointingOn) {
                settings.pointingOn.toggle()
            }
        }
        if settings.voiceCommands, VoiceCommands.isPossible {
            button(voice.isListening ? "mic.fill" : "mic", "Voice commands", active: voice.isListening) { toggleVoice() }
        }
        if settings.roundLabels, !isFrozen {
            button("cylinder.split.1x2.fill", "Round label") {
                guard camera.frame != nil else { flash(L("No picture yet")); return }
                if seeking != .nothing { seek(seeking) }
                if finding { toggleFind() }
                roundLabel.start()
            }
        }
    }

    private var roundLabelControls: AnyView { AnyView(roundLabelControlsParts) }
    private var roundLabelControlsParts: some View {
        VStack(spacing: 14) {
            Text("Turn it slowly")
                .scaledFont(26, .bold)
                .foregroundStyle(roundLabel.lost ? .white : .yellow)
                .padding(.horizontal, 20).padding(.vertical, 10)
                .background(roundLabel.lost ? Color(red: 0.7, green: 0.1, blue: 0.12) : .black.opacity(0.85), in: Capsule())
            Spacer()
            if let preview = roundLabel.preview {
                Image(decorative: preview, scale: 1)
                    .resizable().scaledToFit()
                    .frame(maxHeight: 130)
                    .overlay(Rectangle().stroke(.white, lineWidth: 2))
                    .padding(.horizontal, 14)
            }
            HStack(spacing: 14) {
                wideButton("Cancel", Color(white: 0.17)) { roundLabel.cancel() }
                wideButton("Done", .accentColor) { Task { await finishRoundLabel() } }
            }
            .frame(maxWidth: 420)
            .padding(.horizontal, 14)
        }
        .padding(.vertical, 16)
    }

    private func wideButton(_ title: String, _ colour: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(L(title))
                .scaledFont(20, .bold)
                .lineLimit(1).minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity).padding(.vertical, 16).padding(.horizontal, 8)
                .foregroundStyle(colour == .accentColor ? .black : .white)
                .background(colour, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }

    private func finishRoundLabel() async {
        guard let flat = await roundLabel.finish() else { flash(L("No picture yet")); return }
        shots = [flat]
        shotIndex = 0
        resetFrozenTransform()
        frozenScale = zoomFloor
        Haptics.success(settings.haptics)
        flash(L("Pinch to magnify"))
    }

    private func toggleFind() {
        finding.toggle()
        if finding {
            if seeking == .live { live.stop() }
            seeking = .nothing
            dates.stop()
            places.stop()
        }
        if !finding { finder.clear() }
    }

    private func filterChip(_ f: MagnifierFilter) -> some View {
        Button {
            settings.filter = f
            Haptics.tap(settings.haptics)
        } label: {
            VStack(spacing: 3) {
                if thumbnail != nil {
                    ImageCanvas(image: thumbnail, filter: f, brightness: settings.brightness,
                                contrast: settings.contrast, strength: settings.filterStrength,
                                orientation: .up)
                        .frame(width: 86 * settings.scale, height: 48 * settings.scale)
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                } else {
                    Image(systemName: f.symbol)
                        .font(.system(size: 17 * settings.scale))
                        .frame(height: 48 * settings.scale)
                }
                Text(L(f.label))
                    .font(.system(size: 12 * settings.scale, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2).minimumScaleFactor(0.5)
                    .padding(.horizontal, 5)
                    // Room for two lines, so that every box is the same.
                    .frame(maxHeight: .infinity)
            }
            .padding(.vertical, 4)
            .frame(width: 94 * settings.scale, height: 90 * settings.scale)
            .onLook(settings.filter == f, in: RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L(f.label))
        .accessibilityAddTraits(settings.filter == f ? .isSelected : [])
    }

    // MARK: - Controls

    // Each part hides its type from the whole. Written out in full, the type of
    // this screen is so deep that an iPhone runs out of stack making it.
    private var controls: AnyView { AnyView(controlsParts) }
    private var controlsParts: some View {
        VStack(spacing: 10) {
            if showLenses, canPickLens { lensRow }
            // Side by side when the phone is, to leave more of the picture.
            let layout = sideways ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 10))
            layout {
                if !isFrozen {
                    if settings.showPresets { zoomPresets.layoutPriority(1) }
                } else if shots.count > 1 {
                    shotPager
                }
                zoomRow
            }
            .frame(maxWidth: sideways ? 760 : 560)

            // One row where there is room, as on a Mac, and more where there is
            // not: the button scale goes to 1.8, and a fixed row would then
            // run off a phone.
            CentredFlow(spacing: sideways ? 6 : 10) {
                filtersButton

                button(isFrozen ? "play.fill" : "pause.fill",
                       isFrozen ? "Resume" : "Freeze") { toggleFreeze() }

                button("text.magnifyingglass", "Find", active: finding) { toggleFind() }

                extraButtons

                if isFrozen {
                    button("text.bubble.fill", "Read") { Task { await readAloud() } }
                    button("rectangle.dashed", "Read part") {
                        if finding { toggleFind() }
                        marking = true
                    }
                    button("rotate.right.fill", "Rotate") {
                        withMotion { rotation += .degrees(90) }
                        Haptics.tap(settings.haptics)
                    }
                    button("perspective", "Straighten") { showStraighten = true }
                    if Describer.isSupported {
                        button("sparkles", "Describe") { showDescribe = true }
                    }
                    if FloatingPicture.isSupported, let image = frozen {
                        button("pip.enter", "Float", active: floating.isActive) {
                            floating.toggle(showing: processed(image))
                        }
                    }
                    button("plus.viewfinder", "Add") { Task { await addShot() } }
                    button("square.and.arrow.up", "Share") { share() }
                    button("square.and.arrow.down", "Save") { save() }
                } else {
                    button("text.bubble.fill", "Read", active: seeking == .live) { seek(.live) }
                    #if targetEnvironment(macCatalyst)
                    if settings.showFlip && camera.macCameras.count > 1 { macCameraMenu }
                    #else
                    if settings.showFlip && camera.hasMultipleCameras {
                        button("camera.rotate.fill", "Flip") { camera.flipCamera(); updateOrientation() }
                    }
                    #endif
                    if canPickLens {
                        button("camera.aperture", "Lens", active: showLenses || camera.lens != nil) { showLenses.toggle() }
                    }
                    if FloatingPicture.isSupported, camera.worksInBackground, let image = displayed {
                        button("pip.enter", "Float", active: floating.isActive) {
                            floating.toggle(showing: processed(image))
                        }
                    }
                    if settings.showFocusLock {
                        button("lock.fill", "Lock") {
                            camera.lockFocus()
                            Haptics.success(settings.haptics)
                            flash(L("Focus locked. Tap the picture to unlock."))
                        }
                    }
                }
            }
        }
    }

    #if targetEnvironment(macCatalyst)
    private var macCameraMenu: some View {
        Menu {
            Picker(L("Camera"), selection: Binding(
                get: { camera.macCameraID ?? "" },
                set: { camera.useMacCamera($0); updateOrientation() })) {
                ForEach(camera.macCameras, id: \.uniqueID) {
                    Text(verbatim: $0.localizedName).tag($0.uniqueID)
                }
            }
            .pickerStyle(.inline)
        } label: {
            labelled("camera.fill", "Camera")
        }
        .accessibilityLabel(L("Camera"))
    }
    #endif

    private var canPickLens: Bool { camera.lenses.count > 1 && !camera.usingFrontCamera && !isFrozen }

    /// Plain buttons rather than a menu: the screen is drawn again for every
    /// picture from the camera, and an open menu can lose a tap that way.
    private var lensRow: AnyView { AnyView(lensRowParts) }
    private var lensRowParts: some View {
        CentredFlow(spacing: 8) {
            lensChoice("Automatic", nil)
            ForEach(camera.lenses) { lensChoice($0.label, $0) }
        }
    }

    private func lensChoice(_ name: String, _ lens: CameraController.Lens?) -> some View {
        Button {
            Haptics.tap(settings.haptics)
            showLenses = false
            camera.use(lens)
        } label: {
            Text(L(name))
                .font(.system(size: 15 * min(settings.scale, 1.4), weight: .bold))
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(minWidth: 52, minHeight: 44 * settings.scale)
                .onLook(camera.lens == lens, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(camera.lens == lens ? .isSelected : [])
    }

    /// Tap for the list, hold to switch the last filter on or off.
    private var filtersButton: AnyView { AnyView(filtersButtonParts) }
    private var filtersButtonParts: some View {
        labelled("camera.filters", "Filters", active: showFilters)
            .contentShape(Rectangle())
            .onTapGesture { toggleFilterStrip() }
            .onLongPressGesture { switchFilter() }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L("Filters"))
            .accessibilityAddTraits(showFilters ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { toggleFilterStrip() }
            .accessibilityAction(named: L((MagnifierFilter(rawValue: settings.lastFilterRaw) ?? .invert).label)) { switchFilter() }
    }

    private func toggleFilterStrip() {
        withMotion(.easeOut(duration: 0.18)) { showFilters.toggle() }
        Haptics.tap(settings.haptics)
    }

    private func switchFilter() {
        settings.toggleFilter()
        Haptics.success(settings.haptics)
        flash(L(settings.filter.label))
    }

    /// Magnification of whatever is showing, live or frozen.
    private var zoom: Binding<CGFloat> {
        isFrozen
            ? $frozenScale
            : Binding(get: { CGFloat(camera.zoom) }, set: { camera.zoom = .init($0) })
    }
    private var zoomLimit: CGFloat { isFrozen ? 12 : max(CGFloat(camera.maxZoom), 1) }

    /// Steps to the next power of two: 1, 2, 4, 8.
    private func stepZoom(up: Bool) {
        let power = log2(zoom.wrappedValue)
        let next = pow(2, up ? floor(power + 1.01) : ceil(power - 1.01))
        zoom.wrappedValue = min(max(next, zoomFloor), zoomLimit)
    }

    /// Jump straight to a magnification instead of hunting along a slider.
    private var zoomPresets: AnyView { AnyView(zoomPresetsParts) }
    private var zoomPresetsParts: some View {
        CentredFlow(spacing: 8) {
            ForEach([1.0, 2.0, 5.0, 10.0], id: \.self) { z in
                if z <= camera.maxZoom {
                    Button {
                        camera.zoom = z
                        Haptics.tap(settings.haptics)
                    } label: {
                        Text("\(Int(z))×")
                            .font(.system(size: 15 * min(settings.scale, 1.4), weight: .bold))
                            .monospacedDigit()
                            .frame(width: 52 * settings.scale,
                                   height: 44 * settings.scale)
                            .onLook(abs(camera.zoom - z) < 0.05, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(abs(camera.zoom - z) < 0.05 ? .isSelected : [])
                    .accessibilityLabel("\(Int(z))×")
                }
            }
        }
    }

    /// Slider plus large step buttons: a slider is hard to place precisely
    /// with an unsteady hand, which is the hand this app is built for.
    private var zoomRow: AnyView { AnyView(zoomRowParts) }
    private var zoomRowParts: some View {
        HStack(spacing: 8) {
            if settings.showZoomSteps {
                stepButton("minus", "Zoom out") { stepZoom(up: false) }
            }
            HStack(spacing: 10) {
                Text(String(format: "%.1f×", zoom.wrappedValue))
                    .scaledFont(13, .semibold).monospacedDigit()
                    .lineLimit(1).fixedSize()
                    .frame(minWidth: 42)
                Slider(value: zoom, in: zoomFloor...max(zoomLimit, 2))
                    .accessibilityLabel(L("Zoom"))
                    .accessibilityValue(String(format: "%.1f×", zoom.wrappedValue))
            }
            .padding(.horizontal, 14)
            .frame(height: settings.smallControlSize)
            .foregroundStyle(.white)
            .background(Color(white: 0.17), in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.22), lineWidth: 1))

            if settings.showZoomSteps {
                stepButton("plus", "Zoom in") { stepZoom(up: true) }
            }
        }
    }

    private var shotPager: AnyView { AnyView(shotPagerParts) }
    private var shotPagerParts: some View {
        HStack(spacing: 12) {
            stepButton("chevron.backward", "Previous") {
                showShot(shotIndex - 1)
            }
            Text(verbatim: "\(shotIndex + 1) / \(shots.count)")
                .scaledFont(17, .bold).monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(Color(white: 0.17), in: Capsule())
            stepButton("chevron.forward", "Next") {
                showShot(shotIndex + 1)
            }
            if !settings.simpleMode {
                stepButton("trash", "Delete") {
                    opening?.cancel()
                    shots.remove(at: shotIndex)
                    showShot(min(shotIndex, max(0, shots.count - 1)))
                }
            }
        }
    }

    // MARK: - Simple mode

    /// The five things a magnifier is for, each with its name on it.
    private var simpleControls: AnyView { AnyView(simpleControlsParts) }
    private var simpleControlsParts: some View {
        VStack(spacing: 10) {
            if isFrozen, shots.count > 1 { shotPager }
            HStack(spacing: 10) {
                tile("minus.magnifyingglass", "Zoom out") { stepZoom(up: false) }
                tile("plus.magnifyingglass", "Zoom in") { stepZoom(up: true) }
            }
            HStack(spacing: 10) {
                lightTile
                freezeTile
                readTile
            }
        }
        .frame(maxWidth: 640)
    }

    /// The same buttons down one side, clear of the page.
    private var sideControls: AnyView { AnyView(sideControlsParts) }
    private var sideControlsParts: some View {
        VStack(spacing: 8) {
            tile("plus.magnifyingglass", "Zoom in") { stepZoom(up: true) }
            tile("minus.magnifyingglass", "Zoom out") { stepZoom(up: false) }
            lightTile
            freezeTile
            readTile
        }
        .frame(width: 128 * min(max(settings.scale, 1), 1.4))
        .padding(.top, 10)
    }

    @ViewBuilder private var lightTile: some View {
        if camera.torchAvailable || camera.usingFrontCamera && !isFrozen {
            let on = camera.torchLevel > 0.01 || screenLight
            tile(on ? "flashlight.on.fill" : "flashlight.off.fill", "Light", active: on) { toggleLight() }
        }
    }

    private var freezeTile: some View {
        tile(isFrozen ? "play.fill" : "pause.fill", isFrozen ? "Resume" : "Freeze") { toggleFreeze() }
    }

    private var readTile: some View {
        tile("text.bubble.fill", "Read", active: seeking == .live) { perform(.read) }
    }

    private func tile(_ symbol: String, _ label: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            action()
            Haptics.tap(settings.haptics)
        } label: {
            VStack(spacing: sideways ? 2 : 6) {
                Image(systemName: symbol)
                    .font(.system(size: sideways ? 24 : 34, weight: .bold))
                    .frame(height: sideways ? 28 : 40)
                Text(L(label))
                    .scaledFont(sideways ? 17 : 20, .bold, upTo: sideways ? 1.2 : 2)
                    .lineLimit(1).minimumScaleFactor(0.5)
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: sideways ? 54 : 92 * max(settings.scale, 1),
                   maxHeight: sideways ? .infinity : nil)
            .onLook(active, off: fill(for: label), in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(.white.opacity(0.5), lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L(label))
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    /// Stops whatever has no button any more.
    private func simplify() {
        showFilters = false
        if finding { toggleFind() }
        if seeking != .nothing, seeking != .live { seek(seeking) }
        voice.stop()
    }

    private var markControls: AnyView { AnyView(markControlsParts) }
    private var markControlsParts: some View {
        VStack {
            Text("Draw a box around what you want to hear")
                .scaledFont(22, .bold)
                .multilineTextAlignment(.center)
                .foregroundStyle(.yellow)
                .padding(.horizontal, 20).padding(.vertical, 10)
                .background(.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 18))
                .allowsHitTesting(false)
            Spacer()
            wideButton("Cancel", Color(white: 0.17)) { marking = false }.frame(maxWidth: 300)
        }
        .padding(16)
    }

    // MARK: - Control builders

    private func stepButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button {
            action()
            Haptics.tap(settings.haptics)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: settings.iconSize, weight: .bold))
                .rotationEffect(.degrees(upright.degrees))
                .frame(width: settings.smallControlSize, height: settings.smallControlSize)
                .foregroundStyle(.white)
                .background(Color(white: 0.17), in: Circle())
                .overlay(Circle().stroke(.white.opacity(0.22), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L(label))
    }

    private func button(
        _ symbol: String, _ label: String,
        active: Bool = false, small: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            action()
            Haptics.tap(settings.haptics)
        } label: {
            labelled(symbol, label, small: small, active: active)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L(label))
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    /// Optionally puts the button's name under its icon. Icons alone are a
    /// guess for anyone who cannot see them clearly.
    private func labelled(
        _ symbol: String, _ label: String,
        small: Bool = false, active: Bool = false
    ) -> some View {
        let side = small || sideways ? settings.smallControlSize : settings.controlSize
        // Names are 11 points at the least, which needs a larger button.
        let width = settings.showLabels ? side * 1.45 : side
        let height = settings.showLabels ? side * 1.2 : side
        let corner: CGFloat = settings.showLabels ? 14 : side / 2
        return VStack(spacing: 2) {
            Image(systemName: symbol)
                .font(.system(size: settings.iconSize,
                              weight: settings.boldControls ? .black : .semibold))
                // An icon turned one way over a name turned another confuses.
                .rotationEffect(.degrees(settings.showLabels ? 0 : upright.degrees))
            if settings.showLabels {
                Text(L(label))
                    .font(.system(size: 11 * settings.scale, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2).minimumScaleFactor(0.6)
                    .padding(.horizontal, 4)
            }
        }
        .frame(width: width, height: height)
        .onLook(active, off: fill(for: label), in: RoundedRectangle(cornerRadius: corner))
    }

    /// One steady colour per job, so a button can be found by colour when its
    /// icon is a blur. All are dark enough for the white icon to stand out.
    private func fill(for label: String) -> Color {
        guard settings.colourCoded else { return Color(white: 0.17) }
        switch label {
        case "Freeze":          return Color(red: 0.70, green: 0.10, blue: 0.12)
        case "Resume":          return Color(red: 0.05, green: 0.42, blue: 0.18)
        case "Read", "Read part", "Read table", "Read aloud", "History", "Point at words", "QR codes": return Color(red: 0.08, green: 0.30, blue: 0.72)
        case "Filters":         return Color(red: 0.45, green: 0.15, blue: 0.62)
        case "Share", "Save":   return Color(red: 0.00, green: 0.40, blue: 0.45)
        case "Find", "Describe": return Color(red: 0.62, green: 0.08, blue: 0.38)
        case "Rotate", "Add", "Photo", "Straighten", "Float", "Lens": return Color(red: 0.50, green: 0.28, blue: 0.05)
        default:                return Color(white: 0.17)
        }
    }

    private func colourChip(_ name: String) -> some View {
        Text(name)
            .scaledFont(17, .semibold)
            .padding(.horizontal, 18).padding(.vertical, 10)
            .foregroundStyle(.white)
            .background(Color(white: 0.17), in: Capsule())
            .padding(.bottom, 8)
            .transition(.opacity)
    }

    private func toastView(_ text: String) -> some View {
        Text(text)
            .scaledFont(15, .medium)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16).padding(.vertical, 9)
            .foregroundStyle(.white)
            .background(Color(white: 0.17), in: RoundedRectangle(cornerRadius: 19))
            .padding(.horizontal, 14)
            .transition(.opacity)
    }

    private func unavailableNotice(_ message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "camera.metering.unknown")
                .font(.system(size: 42, weight: .light))
                .accessibilityHidden(true)
            Text(message)
                .scaledFont(16, upTo: 1.5)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)
        }
        .foregroundStyle(.secondary)
    }

    // MARK: - Keyboard

    private var isCovered: Bool {
        showLargeText || showSettings || showHistory || showStraighten || showDescribe
            || shareItems != nil || roundLabel.isActive || marking
    }

    private func perform(_ action: KeyboardActions.Action) {
        switch action {
        case .freeze:     toggleFreeze()
        case .zoomIn:     stepZoom(up: true)
        case .zoomOut:    stepZoom(up: false)
        case .actualSize: zoom.wrappedValue = 1
        case .find:       toggleFind()
        case .filter:     switchFilter()
        case .read:       if isFrozen { Task { await readAloud() } } else { seek(.live) }
        case .rotate:     withMotion { rotation += .degrees(90) }
        case .save:       save()
        case .settings:   showSettings = true
        case .hold:       if !isFrozen { toggleFreeze() }
        case .release:    if isFrozen { toggleFreeze() }
        case .light:      toggleLight()
        case .pause:      if seeking == .live { seek(.live) } else { live.quiet() }
        case .next:       showShot(shotIndex + 1)
        case .previous:   showShot(shotIndex - 1)
        case .done:       break
        case .left:       move(1, 0)
        case .right:      move(-1, 0)
        case .up:         move(0, 1)
        case .down:       move(0, -1)
        }
    }

    // MARK: - Voice, watch and TV

    private func toggleVoice() {
        if voice.isListening { settings.voiceOn = false; voice.stop(); return }
        settings.voiceOn = true
        voiceAskedFor = true
        startVoice()
    }

    /// Listens again if it was left on.
    private func startVoice() {
        guard wantsVoice, UIApplication.shared.applicationState != .background else { return }
        Task {
            let problem = await voice.start()
            voiceAskedFor = false
            // Left or turned off while it was getting ready.
            if !wantsVoice || UIApplication.shared.applicationState == .background { voice.stop() }
            guard let problem else { return }
            flash(L(problem))
            // Nothing that trying again next time would solve.
            if problem != "Something went wrong" { settings.voiceOn = false }
        }
    }

    /// Does what was said. With a sheet open, only what makes sense there.
    private func obey(_ action: KeyboardActions.Action) {
        Haptics.success(settings.haptics)
        guard isCovered else { perform(action); return }
        if action == .done {
            reader.stopSpeaking()
            marking = false
            showLargeText = false
            showSettings = false
            showHistory = false
            showDescribe = false
            return
        }
        if action == .pause { reader.pause(); return }
        guard showLargeText else { return }
        switch action {
        case .release, .read: if !reader.isSpeaking { reader.speak() }
        case .next:     reader.skip(forward: true)
        case .previous: reader.skip(forward: false)
        case .zoomIn:   readerSize = min(readerSize * 1.25, 96)
        case .zoomOut:  readerSize = max(readerSize / 1.25, 18)
        default: break
        }
    }

    private func toggleLight() {
        if camera.torchAvailable {
            camera.torchLevel = camera.torchLevel > 0.01 ? 0 : 1
        } else if camera.usingFrontCamera, !isFrozen {
            setScreenLight(!screenLight)
        }
    }

    private func showShot(_ index: Int) {
        guard shots.indices.contains(index) else { return }
        shotIndex = index
        resetFrozenTransform()
        if fromFile { frozenScale = zoomFloor }
    }

    private func obeyWatch(_ command: RemoteCommand) {
        guard !isCovered else { return }
        switch command {
        case .freeze: toggleFreeze()
        case .light:  toggleLight()
        case .zoom(let to): zoom.wrappedValue = min(max(to, min(zoomFloor, 1)), zoomLimit)
        case .state:  break
        }
    }

    private var remoteState: RemoteState {
        var state = RemoteState()
        state.frozen = isFrozen
        state.light = camera.torchAvailable ? camera.torchLevel > 0.01 : nil
        state.zoom = (Double(zoom.wrappedValue) * 10).rounded() / 10
        state.least = min(Double(zoomFloor), 1)
        state.most = max(Double(zoomLimit), 2)
        return state
    }

    private var tvPicture: TVPicture {
        guard tv.isConnected else { return TVPicture() }
        return TVPicture(
            image: displayed, filter: settings.filter, brightness: settings.brightness,
            contrast: settings.contrast, strength: settings.filterStrength,
            mirrored: camera.usingFrontCamera && !isFrozen,
            scale: isFrozen ? frozenScale : 1, offset: isFrozen ? frozenOffset : .zero,
            rotation: isFrozen ? rotation : .zero, phone: canvasSize)
    }

    /// Looks further to one side of a frozen picture, a quarter of the view at a time.
    private func move(_ x: CGFloat, _ y: CGFloat) {
        frozenOffset.width += x * canvasSize.width / 4
        frozenOffset.height += y * canvasSize.height / 4
        accumulatedOffset = frozenOffset
    }

    // MARK: - Actions

    /// Applies whatever a Siri phrase, a Shortcut or the Action button asked
    /// for. The camera may not be running yet, so this waits for it.
    private func applyLaunchRequest() {
        let request = LaunchRequest.take()
        guard request.light || request.zoom != nil else { return }
        Task {
            for _ in 0..<20 where camera.state != .running {
                try? await Task.sleep(for: .milliseconds(100))
            }
            if let zoom = request.zoom {
                camera.zoom = min(max(zoom, 1), camera.maxZoom)
            }
            if request.light, camera.torchAvailable {
                camera.torchLevel = 1
            }
        }
    }

    /// 1× fills the screen, which crops a picture of another shape. This is
    /// the zoom at which all of a held picture can be seen.
    private var zoomFloor: CGFloat {
        guard let size = frozen?.extent.size, canvasSize.width > 0, canvasSize.height > 0 else { return 1 }
        let x = canvasSize.width / size.width, y = canvasSize.height / size.height
        return min(x, y) / max(x, y)
    }

    private func resetFrozenTransform() {
        frozenScale = 1
        frozenOffset = .zero
        accumulatedOffset = .zero
        rotation = .zero
    }

    private func toggleFreeze() {
        if isFrozen {
            opening?.cancel()
            fromFile = false
            shots.removeAll()
            shotIndex = 0
            resetFrozenTransform()
            reader.clear()
        } else if let frame = camera.frame {
            shots = [frame]
            shotIndex = 0
            Haptics.success(settings.haptics)
            flash(L("Freeze"))
            sharpen(frame)
        } else {
            flash(L("No picture yet"))
        }
    }

    /// Holds another frame alongside the current one, so two sides of a
    /// label or two lines of a menu can be compared without re-aiming.
    private func addShot() async {
        // The camera rests while a picture is held, so its last frame is old.
        let fresh = await camera.freshFrame()
        guard isFrozen else { return }
        camera.rest()
        guard let frame = fresh else { flash(L("No picture yet")); return }
        shots.append(frame)
        shotIndex = shots.count - 1
        resetFrozenTransform()
        Haptics.success(settings.haptics)
        flash("\(L("Photo")) \(shots.count)")
        sharpen(frame)
    }

    /// Swaps a held video frame for a full-resolution still once it arrives.
    private func sharpen(_ frame: CIImage) {
        Task {
            guard let still = await camera.captureStill(),
                  let i = shots.firstIndex(where: { $0 === frame }) else { return }
            shots[i] = still
        }
    }

    /// - Parameter box: the part of the screen to read, or nil for the whole picture.
    private func readAloud(only box: CGRect? = nil, table: Bool = false) async {
        guard var image = frozen, !reader.isWorking else { return }
        if let box {
            guard let part = part(of: image, in: box) else { flash(L("No text found")); return }
            image = part
        }
        if reader.isSpeaking { reader.stopSpeaking(); return }
        reader.rate = settings.speechRate
        await reader.recognise(in: FilterEngine.apply(
            settings.filter, to: turned(image, by: rotation.degrees - upright.degrees),
            brightness: settings.brightness, contrast: settings.contrast,
            strength: settings.filterStrength), table: table)
        // Gone back to the camera while waiting.
        guard isFrozen else { reader.clear(); return }
        if reader.recognisedText.isEmpty {
            flash(L("No text found"))
        } else {
            if settings.keepHistory { history.add(reader.recognisedText) }
            showLargeText = true
            if settings.speakAtOnce { reader.speak() }
        }
    }

    /// What is inside a box drawn on the screen.
    private func part(of image: CIImage, in box: CGRect) -> CIImage? {
        let a = imagePosition(box.origin, in: canvasSize, image: image)
        let b = imagePosition(CGPoint(x: box.maxX, y: box.maxY), in: canvasSize, image: image)
        // A turned picture swaps the corners about.
        let unit = MarkPart.box(a, b).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        guard !unit.isNull, unit.width > 0, unit.height > 0 else { return nil }
        let e = image.extent
        let crop = CGRect(x: e.minX + unit.minX * e.width, y: e.maxY - unit.maxY * e.height,
                          width: unit.width * e.width, height: unit.height * e.height).integral.intersection(e)
        guard crop.width > 2, crop.height > 2 else { return nil }
        return image.cropped(to: crop)
            .transformed(by: CGAffineTransform(translationX: -crop.minX, y: -crop.minY))
    }

    /// The image turned the way it is shown, so that reading, sharing and
    /// saving match what is on screen.
    private func turned(_ image: CIImage) -> CIImage { turned(image, by: rotation.degrees) }

    /// Reading also allows for the phone itself being held sideways.
    private func turned(_ image: CIImage, by degrees: Double) -> CIImage {
        switch (Int(degrees.rounded()) % 360 + 360) % 360 {
        case 90:  return image.oriented(.right)
        case 180: return image.oriented(.down)
        case 270: return image.oriented(.left)
        default:  return image
        }
    }

    private func renderedFrozen() -> UIImage? {
        guard let image = frozen else { return nil }
        let filtered = processed(turned(image))
        guard let cg = FilterEngine.context.createCGImage(filtered, from: filtered.extent)
        else { return nil }
        return UIImage(cgImage: cg)
    }

    private func processed(_ image: CIImage) -> CIImage {
        FilterEngine.apply(
            settings.filter, to: image,
            brightness: settings.brightness, contrast: settings.contrast,
            strength: settings.filterStrength)
    }

    /// Removed again once it has been shared.
    private static let sharedFile = FileManager.default.temporaryDirectory.appendingPathComponent("magnified.jpg")

    private func share() {
        // A new JPEG made from the pixels alone, under a fixed name, so no
        // place, time or camera details go with it.
        let file = Self.sharedFile
        guard let data = renderedFrozen()?.jpegData(compressionQuality: 0.92),
              (try? data.write(to: file, options: .atomic)) != nil
        else { flash(L("Something went wrong")); return }
        shareItems = [file]
    }

    private func save() {
        guard let image = renderedFrozen(), let data = image.jpegData(compressionQuality: 0.95)
        else { return }

        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                Task { @MainActor in flash(L("Photos access is off")) }
                return
            }
            PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset()
                    .addResource(with: .photo, data: data, options: nil)
            } completionHandler: { ok, _ in
                Task { @MainActor in
                    Haptics.success(settings.haptics)
                    flash(ok ? L("Saved to Photos") : L("Something went wrong"))
                }
            }
        }
    }

    private func load(_ item: PhotosPickerItem?) async {
        guard let item,
              let data = try? await item.loadTransferable(type: Data.self)
        else { return }
        // Otherwise the same photo could not be chosen again.
        photoItem = nil
        open(Incoming(data))
    }

    /// Shows a picture, or the pages of a PDF as they become ready.
    private func open(_ file: Incoming?) {
        opening?.cancel()
        showLargeText = false
        showSettings = false
        showHistory = false
        showStraighten = false
        showDescribe = false
        marking = false
        if roundLabel.isActive { roundLabel.cancel() }
        reader.clear()
        guard let file else { flash(L("Something went wrong")); return }
        // What was found belongs to the picture before.
        dates.stop()
        places.stop()
        codes.stop()
        opening = Task {
            let pages = min(file.count, Incoming.mostPages)
            for number in 1...pages {
                let image = await file.page(number)
                guard !Task.isCancelled else { return }
                guard let image else {
                    if number == 1 { flash(L("Something went wrong")); return }
                    continue
                }
                if number > 1 { shots.append(image); continue }
                shots = [image]
                fromFile = true
                showShot(0)
                flash(file.count > pages ? L("Only the first %d pages are shown", pages) : L("Pinch to magnify"))
            }
        }
    }

    private func flash(_ message: String) {
        withAnimation { toast = message }
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation { toast = nil }
        }
    }
}
