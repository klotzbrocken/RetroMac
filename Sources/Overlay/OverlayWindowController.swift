import AppKit
import Metal
import MetalKit
import ScreenCaptureKit
import os

enum CaptureMode {
    case fullScreen
    case singleDisplay(CGDirectDisplayID)
    case singleWindow(SCWindow)
    /// The desktop and RetroMac's own desktop icons, and nothing else.
    ///
    /// A full-screen overlay like `.fullScreen`, but sat BELOW application windows and fed by a
    /// capture that includes only the wallpaper and the icon layer. That is what lets one shader
    /// pass cover the desktop picture and the icons in a single screen-space raster — filtering
    /// them separately restarts the pattern in each one and the lines do not line up — while
    /// every application window, sitting above the overlay, is left alone.
    case desktopScope
}

final class OverlayWindowController: NSObject, MTKViewDelegate {
    private var windows: [NSWindow] = []
    private var metalViews: [MTKView] = []
    private(set) var renderer: RetroRenderer!
    private var captureManagers: [ScreenCaptureManager] = []
    private var device: MTLDevice!
    private var overlayManager: OverlayManager!
    private(set) var captureMode: CaptureMode = .fullScreen
    private var didHideSystemUI = false
    private var trackingTimer: DispatchSourceTimer?
    private var trackedWindowID: CGWindowID = 0
    private var didReceiveFirstFrame = false
    private var spaceObserver: NSObjectProtocol?   // re-assert overlay onto a new (fullscreen) Space
    private var screenObserver: NSObjectProtocol?  // the beam simulator follows the panels' refresh
    /// Per view: last draw time and a smoothed draw interval, for the beam simulator's rate check.
    private var beamClock: [ObjectIdentifier: (last: CFTimeInterval, interval: Double)] = [:]

    private var viewTextures: [ObjectIdentifier: MTLTexture] = [:]
    private var gates: [ObjectIdentifier: DrawGate] = [:]
    private let textureLock = OSAllocatedUnfairLock()
    private var resizeDebounceTimer: DispatchSourceTimer?
    private var trackingIsMoving = false

    /// While this deadline is in the future, incoming capture frames are dropped and the last one
    /// keeps being presented.
    ///
    /// For the moment the desktop picture is swapped. This overlay is opaque and shows exactly
    /// what the capture delivers, and macOS hands out a black frame or two while it exchanges the
    /// wallpaper — without the effect you would see its own crossfade instead. Holding the last
    /// good frame turns a black flash into a still that then snaps to the new desktop.
    private var holdFramesUntil: CFTimeInterval = 0

    /// Freeze what is on screen for `seconds`. Called when something is known to be about to
    /// disturb the desktop, rather than guessed at from the picture.
    func holdCurrentFrame(for seconds: Double) {
        textureLock.withLock { holdFramesUntil = CACurrentMediaTime() + seconds }
    }

    var intensity: Float {
        get { renderer?.intensity ?? 1.0 }
        set { renderer?.intensity = newValue }
    }

    var vignetteIntensity: Float {
        get { renderer?.vignetteIntensity ?? 0.0 }
        set { renderer?.vignetteIntensity = newValue }
    }

    static func create(mode: CaptureMode = .fullScreen) async throws -> OverlayWindowController {
        let controller = OverlayWindowController()
        controller.captureMode = mode
        try controller.setupMetal()
        await controller.setupWindows()
        return controller
    }

    private func setupMetal() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw SetupError.noMetalDevice
        }
        self.device = device
        self.renderer = try RetroRenderer(device: device)
        self.overlayManager = OverlayManager(device: device)
    }

    private static func cgRectToNS(_ cgRect: CGRect) -> NSRect {
        // Use CGMainDisplayID for correct primary display height in all multi-monitor setups.
        // CG coordinate space has origin at top-left of primary display; NS at bottom-left.
        let primaryHeight = CGDisplayBounds(CGMainDisplayID()).height
        return NSRect(
            x: cgRect.origin.x,
            y: primaryHeight - cgRect.origin.y - cgRect.height,
            width: cgRect.width,
            height: cgRect.height
        )
    }

    @MainActor
    private func setupWindows() {
        let settings = AppSettings.shared

        switch captureMode {
        case .fullScreen, .desktopScope:
            for screen in NSScreen.screens {
                createOverlayWindow(frame: screen.frame, screen: screen)
            }
        case .singleDisplay(let displayID):
            // Resolve to EXACTLY ONE screen so the single capture stream (which feeds
            // metalViews[0]) always lines up with the single overlay window. A stored
            // targetDisplayID can go stale across reboots / display reconnects — if it no
            // longer matches any screen, fall back to the main display instead of spraying
            // windows over every screen (which left only the main monitor rendering).
            let target = NSScreen.screens.first(where: { $0.displayID == displayID }) ?? NSScreen.main
            if let screen = target {
                if screen.displayID != displayID {
                    print("[Overlay] singleDisplay: stored id \(displayID) not found — falling back to \(screen.localizedName) (id=\(screen.displayID))")
                }
                createOverlayWindow(frame: screen.frame, screen: screen)
            }
        case .singleWindow(let scWindow):
            let nsFrame = Self.cgRectToNS(scWindow.frame)
            let nsMidPoint = CGPoint(x: nsFrame.midX, y: nsFrame.midY)
            let targetScreen = NSScreen.screens.first(where: { $0.frame.contains(nsMidPoint) }) ?? NSScreen.main!
            createOverlayWindow(frame: nsFrame, screen: targetScreen)
        }
    }

    @MainActor
    private func createOverlayWindow(frame: NSRect, screen: NSScreen?) {
        let fps = effectiveFPS(for: screen)
        let metalView = MTKView(frame: NSRect(origin: .zero, size: frame.size), device: device)
        metalView.isPaused = true
        metalView.enableSetNeedsDisplay = false
        metalView.preferredFramesPerSecond = fps
        metalView.colorPixelFormat = .bgra8Unorm
        metalView.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        metalView.layer?.isOpaque = false
        metalView.presentsWithTransaction = false
        metalView.delegate = self

        // NOTE: do NOT pass `screen:` here. When a screen is supplied, AppKit interprets
        // contentRect RELATIVE to that screen's origin — but `frame` is already in GLOBAL
        // coordinates. On a secondary display (non-zero origin, e.g. the built-in when an
        // external is main) that double-applies the offset and pushes the window offscreen
        // (window.screen == nil), so it renders but is never visible. Create in global
        // coordinates and set the frame explicitly.
        _ = screen
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.setFrame(frame, display: false)
        // singleWindow overlay needs level 28 (above TV window at 25, above dock at 24, above start menu at 27)
        // fullScreen/singleDisplay uses level 28 (above start menu at 27)
        let overlayLevel: Int
        switch captureMode {
        case .desktopScope:
            // Above the desktop icon layer, which sits at normalWindow - 2, and BELOW every
            // application window. That position is the whole point of the mode: the overlay
            // replaces what it covers (wallpaper and icons) and cannot touch what is above it.
            overlayLevel = Int(CGWindowLevelForKey(.normalWindow)) - 1
        default:
            overlayLevel = 28
        }
        window.level = NSWindow.Level(rawValue: overlayLevel)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.ignoresMouseEvents = true
        window.setAccessibilityElement(false)   // drawing only: no "new window" for VoiceOver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.hasShadow = false
        window.contentView = metalView

        self.windows.append(window)
        self.metalViews.append(metalView)
    }

    private var shouldHideSystemUI = false

    /// The rate for BOTH the capture stream and the view, resolved in one place.
    ///
    /// The desktop scope covers the dock, so from the moment it is on, the dock's magnification is
    /// only ever SEEN through this pipeline: a 0.18 second ease at 30 fps is about five frames,
    /// which is what makes it look stepped. Every performance profile returns 30
    /// (`Settings.swift:58`), so left alone this mode would always be the steppy one.
    ///
    /// A rate the user picked themselves is honoured — `targetFPSUserSet` already records that,
    /// and silently overriding a deliberate choice for lower power would be worse than a stepped
    /// animation. The other capture modes keep today's value; raising their default is a separate
    /// decision about battery, and this is the mode whose whole point is that it stays on.
    ///
    /// Per screen, not one number for all of them. The first version took the maximum across every
    /// attached display and handed it to every stream, so a 120 Hz panel drove the capture of a
    /// 60 Hz one at twice the rate it could ever show.
    @MainActor
    private func effectiveFPS(for screen: NSScreen?) -> Int {
        // The beam simulator scans 60 or 50 Hz tube refreshes: it wants exactly one picture per refresh.
        if isBeamSim { return BeamSim.crtHz(forRefresh: screen?.maximumFramesPerSecond ?? 120) }
        let settings = AppSettings.shared
        guard isDesktopScope, !settings.targetFPSUserSet else { return settings.targetFPS }
        // The display's own rate: this mode carries the dock's magnification, and every frame it
        // does not get is a step in that animation. Capped at 120 so an exotic panel cannot ask
        // for a rate the capture will not keep up with anyway.
        let refresh = screen?.maximumFramesPerSecond
            ?? NSScreen.main?.maximumFramesPerSecond
            ?? 60
        return max(settings.targetFPS, min(refresh, 120))
    }

    var isDesktopScope: Bool {
        if case .desktopScope = captureMode { return true }
        return false
    }

    private var isBeamSim: Bool { renderer?.presetName == BeamSim.presetID }

    /// The beam simulator draws at the panel's own refresh and captures at the tube's 60 Hz;
    /// every other preset draws at the capture rate, as before.
    @MainActor
    private func applyFrameRates() {
        let beam = isBeamSim
        for (view, window) in zip(metalViews, windows) {
            view.preferredFramesPerSecond = beam ? (window.screen?.maximumFramesPerSecond ?? 60) : effectiveFPS(for: window.screen)
        }
        beamClock.removeAll()
        // shortcut: one rate for every stream; only the desktop scope rates screens apart, and it never runs the beam.
        for manager in captureManagers { manager.setFrameRate(fps: effectiveFPS(for: nil)) }
    }

    /// Panel refreshes per tube refresh for this draw, or 1 while the view is not actually
    /// drawing at its panel's rate (`BeamSim.framesPerHz`).
    private func beamFramesPerHz(for view: MTKView) -> Double {
        let id = ObjectIdentifier(view)
        let now = CACurrentMediaTime()
        let refresh = view.preferredFramesPerSecond
        var clock = beamClock[id] ?? (now, 1.0 / Double(max(refresh, 1)))
        let dt = now - clock.last
        if dt > 0, dt < 0.25 { clock.interval += (dt - clock.interval) * 0.05 }   // a pause is not a rate
        clock.last = now
        beamClock[id] = clock
        return BeamSim.framesPerHz(refresh: refresh, measuredRate: 1.0 / clock.interval)
    }


    /// The only windows the desktop scope keeps in its capture: RetroMac's own desktop icon layer
    /// and its dock. Everything else, this app's other windows included, is filtered out — which
    /// is also what stops the overlay from filming itself.
    ///
    /// The dock is in here because it is lowered into this band while the mode runs. One capture
    /// and one shader pass over wallpaper, icons and dock together is the only way their raster
    /// can be continuous: a separate pass computes its pattern from its own picture and restarts
    /// it, which is exactly what a second dock pass did before this.
    ///
    /// Recomputed rather than fixed, because the set changes while the mode runs: a Windows
    /// start menu is a window that only exists while it is open. A fixed list would have the
    /// capture's one-second refresh start EXCLUDING it a second after it appeared, and since it
    /// now lives below the opaque overlay, excluded means invisible.
    ///
    /// Always via `MainActor.run` from the async capture path, never `assumeIsolated`: that is a
    /// hard trap, not a warning, and it took the whole process down once already.
    @MainActor
    func desktopBandWindowIDs() -> [CGWindowID] {
        let normal = Int(CGWindowLevelForKey(.normalWindow))
        let ownOverlays = Set(windows.map { $0.windowNumber })
        return NSApp.windows
            .filter { $0.isVisible && $0.level.rawValue < normal && !ownOverlays.contains($0.windowNumber) }
            .map { CGWindowID($0.windowNumber) }
    }

    private var desktopScopeWindowIDs: [CGWindowID] = []

    func loadOverlays() {
        let settings = AppSettings.shared
        overlayManager.loadScanline(named: settings.effectiveScanlineOverlayName)
        overlayManager.loadReflection(named: settings.effectiveReflectionName)
        syncOverlayTextures()

        if let t = overlayManager.scanlineTexture {
            print("[Overlay] Scanline loaded: \(t.width)×\(t.height)")
        } else if !settings.scanlineOverlayName.isEmpty {
            print("[Overlay] Scanline FAILED to load: '\(settings.scanlineOverlayName)'")
        }
        if let t = overlayManager.reflectionTexture {
            print("[Overlay] Reflection loaded: \(t.width)×\(t.height)")
        } else if !settings.reflectionName.isEmpty {
            print("[Overlay] Reflection FAILED to load: '\(settings.reflectionName)'")
        }
    }

    func syncOverlayTextures() {
        let settings = AppSettings.shared
        renderer.scanlineTexture = overlayManager.scanlineTexture
        renderer.reflectionTexture = overlayManager.reflectionTexture
        renderer.scanlineIntensity = settings.scanlineOverlayIntensity
        renderer.reflectionIntensity = settings.reflectionIntensity
    }

    /// Streams that started and have not been ended by the system (Audit 46).
    private var liveStreams: Set<ObjectIdentifier> = []
    /// Screens whose capture failed to start while others run.
    private(set) var failedScreens: [String] = []
    /// Called on the main thread when the system has ended every stream; the overlay is down by then.
    var onStreamsLost: (() -> Void)?

    func start(presetName: String) async throws {
        // A start that throws takes its windows down again: they are already in front, and
        // left there they would sit over the screen, transparent, until the next start.
        var started = false
        defer { if !started { stop() } }
        try renderer.loadShader(named: presetName)
        loadOverlays()

        let settings = AppSettings.shared

        let isFullscreenMode: Bool
        switch captureMode {
        case .fullScreen, .singleDisplay: isFullscreenMode = true
        case .singleWindow, .desktopScope: isFullscreenMode = false
        }
        // The desktop scope still wants the Space observer that keeps a full-screen overlay
        // asserted, it just must not hide the menu bar and dock: it is not a whole-screen effect.
        let wantsSpaceObserver = isFullscreenMode || isDesktopScope

        shouldHideSystemUI = isFullscreenMode && settings.hideSystemUI
        didReceiveFirstFrame = false

        await MainActor.run {
            for window in self.windows { window.orderFrontRegardless() }
            // After ordering in, so each window knows its screen and that screen's refresh.
            if self.isBeamSim { self.applyFrameRates() }

            // Full-screen overlay sometimes "falls off" when a window enters its own
            // native fullscreen Space. Re-assert the overlay to the front whenever the
            // active Space changes (mirrors the dock controller's space handling).
            if wantsSpaceObserver, self.spaceObserver == nil {
                self.spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
                    forName: NSWorkspace.activeSpaceDidChangeNotification,
                    object: nil, queue: .main
                ) { [weak self] _ in
                    guard let self = self else { return }
                    for window in self.windows { window.orderFrontRegardless() }
                    // Entering fullscreen can drop us briefly; assert again once it settles.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                        self?.windows.forEach { $0.orderFrontRegardless() }
                    }
                }
            }

            // A panel can drop to 60 Hz while the beam runs (another display, a lower refresh in
            // Displays settings): it then hands over to CRT Lite instead of blinking at 30 Hz.
            if self.screenObserver == nil {
                self.screenObserver = NotificationCenter.default.addObserver(
                    forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
                ) { [weak self] _ in
                    Task { @MainActor in
                        guard let self, self.isBeamSim else { return }
                        if BeamSim.isAvailableOnTarget {
                            self.applyFrameRates()
                        } else {
                            (NSApp.delegate as? AppDelegate)?.applyPreset(BeamSim.fallbackPreset)
                        }
                    }
                }
            }
        }

        try await Task.sleep(nanoseconds: 500_000_000)

        let windowIDs = await MainActor.run {
            self.windows.map { CGWindowID($0.windowNumber) }
        }
        if isDesktopScope {
            self.desktopScopeWindowIDs = await MainActor.run { self.desktopBandWindowIDs() }
            print("[Overlay] Desktop scope keeps window(s): \(self.desktopScopeWindowIDs)")
            // Same reasoning as the capture-side guard: an opaque overlay fed by a capture that
            // has neither the dock nor the icons in it hides both and looks like they are gone.
            if self.desktopScopeWindowIDs.isEmpty {
                throw SetupError.noDesktopWindows
            }
        }

        switch captureMode {
        case .fullScreen, .desktopScope:
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let screens = await MainActor.run { NSScreen.screens }

            print("[Overlay] NSScreen displays: \(screens.map { "\($0.localizedName)(id=\($0.displayID))" })")
            print("[Overlay] SCDisplay displays: \(content.displays.map { "id=\($0.displayID) \($0.width)x\($0.height)" })")

            var lastError: Error?
            for (index, screen) in screens.enumerated() {
                guard index < metalViews.count else { break }
                let metalView = metalViews[index]
                let displayID = screen.displayID
                // This screen's rate, not the fastest attached one.
                let captureFPS = await MainActor.run { self.effectiveFPS(for: screen) }

                guard let scDisplay = content.displays.first(where: { $0.displayID == displayID }) else {
                    print("[Overlay] No SCDisplay match for \(screen.localizedName) (id=\(displayID)) — trying by index")
                    if index < content.displays.count {
                        let fallbackID = content.displays[index].displayID
                        print("[Overlay] Using SCDisplay index \(index) (id=\(fallbackID)) for \(screen.localizedName)")
                        let manager = ScreenCaptureManager(device: device)
                        captureManagers.append(manager)
                        connect(manager, to: metalView, captureFPS: captureFPS)
                        do {
                            if self.isDesktopScope {
                                try await manager.startDisplayIncludingOnly(fallbackID, windowIDs: self.desktopScopeWindowIDs, content: content)
                            } else {
                                try await manager.startDisplay(fallbackID, excludingWindowIDs: windowIDs, content: content)
                            }
                            print("[Overlay] Started capture for display \(fallbackID) (fallback for \(screen.localizedName))")
                            liveStreams.insert(ObjectIdentifier(manager))
                        } catch {
                            print("[Overlay] Failed to start display \(fallbackID): \(error)")
                            failedScreens.append(screen.localizedName); lastError = error
                            if case ScreenCaptureManager.CaptureError.cannotExcludeSelf = error { throw error }   // every display would fail alike
                        }
                    }
                    continue
                }

                let manager = ScreenCaptureManager(device: device)
                captureManagers.append(manager)

                connect(manager, to: metalView, captureFPS: captureFPS)
                do {
                    if isDesktopScope {
                        // The set is re-read on every refresh, so a start menu that opens later
                        // is kept rather than filtered out from under the overlay.
                        manager.scopeKeepProvider = { [weak self] in self?.desktopBandWindowIDs() ?? [] }
                        try await manager.startDisplayIncludingOnly(displayID, windowIDs: desktopScopeWindowIDs, content: content)
                    } else {
                        try await manager.startDisplay(displayID, excludingWindowIDs: windowIDs, content: content)
                    }
                    print("[Overlay] Started capture for display \(displayID) (\(screen.localizedName))")
                    liveStreams.insert(ObjectIdentifier(manager))
                } catch {
                    print("[Overlay] Failed to start display \(displayID) (\(screen.localizedName)): \(error)")
                    failedScreens.append(screen.localizedName); lastError = error
                    if case ScreenCaptureManager.CaptureError.cannotExcludeSelf = error { throw error }   // every display would fail alike
                }
            }
            // Audit 46: with no display delivering, the effect is not on, whatever the windows show.
            guard !liveStreams.isEmpty else { throw lastError ?? ScreenCaptureManager.CaptureError.noDisplay }

        case .singleDisplay(let displayID):
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            print("[Overlay] singleDisplay requested: \(displayID)")
            print("[Overlay] Available SCDisplays: \(content.displays.map { "id=\($0.displayID) \($0.width)x\($0.height)" })")

            // Resolve to the SAME screen the overlay window landed on (setupWindows uses the
            // identical "match by id, else main" fallback), so a stale targetDisplayID can't
            // make us capture one display while the window sits on another.
            let resolvedScreen: NSScreen? = await MainActor.run {
                let exact = NSScreen.screens.first(where: { $0.displayID == displayID })
                return exact ?? NSScreen.main
            }
            let effectiveID: CGDirectDisplayID
            if content.displays.contains(where: { $0.displayID == displayID }) {
                effectiveID = displayID
            } else if let screen = resolvedScreen,
                      let scDisplay = content.displays.first(where: {
                          Int($0.width) == Int(screen.frame.width) && Int($0.height) == Int(screen.frame.height)
                      }) {
                print("[Overlay] ID mismatch — matched by resolution: \(scDisplay.displayID)")
                effectiveID = scDisplay.displayID
            } else if let mainSC = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) {
                print("[Overlay] singleDisplay: no match for \(displayID) — falling back to main display \(mainSC.displayID)")
                effectiveID = mainSC.displayID
            } else if let firstSC = content.displays.first {
                print("[Overlay] singleDisplay: no match for \(displayID) — falling back to first available display \(firstSC.displayID)")
                effectiveID = firstSC.displayID
            } else {
                effectiveID = displayID
            }

            let manager = ScreenCaptureManager(device: device)
            captureManagers.append(manager)
            let captureFPS = await MainActor.run { self.effectiveFPS(for: resolvedScreen) }
            connect(manager, to: metalViews[0], captureFPS: captureFPS)
            do {
                try await manager.startDisplay(effectiveID, excludingWindowIDs: windowIDs, content: content)
                liveStreams.insert(ObjectIdentifier(manager))
                print("[Overlay] Started single-display capture for \(effectiveID)")
            } catch {
                // Don't abort the whole overlay (which would leave a stuck transparent
                // window) — log so the failing display is visible in the user's console.
                print("[Overlay] FAILED single-display capture for \(effectiveID): \(error)")
                throw error
            }

        case .singleWindow(let scWindow):
            let manager = ScreenCaptureManager(device: device)
            captureManagers.append(manager)
            let captureFPS = await MainActor.run {
                self.effectiveFPS(for: self.windows.first?.screen ?? NSScreen.main)
            }
            connect(manager, to: metalViews[0], captureFPS: captureFPS, hideSystemUI: false)
            try await manager.startWindow(scWindow, excludingWindowIDs: windowIDs)
            liveStreams.insert(ObjectIdentifier(manager))
            self.trackedWindowID = scWindow.windowID
            startWindowTracking()

        }

        started = true
        print("[Overlay] Active.")
    }

    private func handleFirstFrame() {
        guard !didReceiveFirstFrame else { return }
        didReceiveFirstFrame = true
        print("[Overlay] First frame → rendering")
        if shouldHideSystemUI {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let self = self, self.didReceiveFirstFrame else { return }
                SystemUIHelper.hideMenuBarAndDock()
                self.didHideSystemUI = true
                print("[Overlay] System UI hidden via System Events")
            }
        }
    }

    private func connect(_ manager: ScreenCaptureManager, to metalView: MTKView, captureFPS: Int, hideSystemUI: Bool = true) {
        let viewID = ObjectIdentifier(metalView)
        manager.onNewFrame = { [weak self] texture, changed in
            self?.textureLock.withLock {
                guard let self else { return }
                let now = CACurrentMediaTime()
                guard now >= self.holdFramesUntil else {
                    self.gates[viewID, default: DrawGate()].skippedPicture()
                    return
                }
                self.viewTextures[viewID] = texture
                self.gates[viewID, default: DrawGate()].received(changed: changed, at: now)
            }
        }
        manager.onFirstFrame = { [weak self] in
            // Hop to main: MTKView.isPaused and UI/state must be touched on the main
            // thread — this callback fires on the capture queue.
            DispatchQueue.main.async {
                guard let self = self else { return }
                metalView.isHidden = false
                metalView.isPaused = false
                if hideSystemUI {
                    self.handleFirstFrame()
                } else {
                    self.didReceiveFirstFrame = true
                    print("[Overlay] First frame → rendering")
                }
            }
        }
        manager.onStopped = { [weak self, weak manager, weak metalView] error in
            guard let self, let manager, let metalView else { return }
            self.streamStopped(manager, view: metalView, error: error)
        }
        manager.setFrameRate(fps: captureFPS)
    }

    /// Seconds before each try to start a stopped stream again.
    static let retryDelays: [Double] = [0.5, 1, 2, 4]
    private var retries: [ObjectIdentifier: (count: Int, last: CFTimeInterval)] = [:]

    /// The system ended a stream (displays rearranged, the capture service restarted). Its screen
    /// shows the plain desktop meanwhile, never the last picture; after the last try it stays so.
    private func streamStopped(_ manager: ScreenCaptureManager, view: MTKView, error: Error) {
        let id = ObjectIdentifier(manager)
        guard liveStreams.contains(id) else { return }
        view.isPaused = true
        view.isHidden = true
        textureLock.withLock { viewTextures[ObjectIdentifier(view)] = nil }

        let now = CACurrentMediaTime()
        var retry = retries[id] ?? (0, now)
        if now - retry.last > 30 { retry.count = 0 }   // it ran again for a while
        let windowGone = trackedWindowID != 0
            && (CGWindowListCopyWindowInfo(.optionIncludingWindow, trackedWindowID) as? [Any])?.isEmpty != false
        guard ScreenCaptureManager.mayRestart(after: error), !windowGone, retry.count < Self.retryDelays.count else {
            liveStreams.remove(id)
            guard liveStreams.isEmpty else { return }
            // The last stream ended: the menu bar and Dock may still be hidden. Take it all down.
            print("[Overlay] Every capture stream stopped — shutting down.")
            stop()
            onStreamsLost?()
            return
        }
        let delay = Self.retryDelays[retry.count]
        retries[id] = (retry.count + 1, now + delay)
        print("[Overlay] Capture stopped, try \(retry.count + 1) of \(Self.retryDelays.count) in \(delay) s")
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak manager, weak view] in
            guard let self, let manager, self.liveStreams.contains(id) else { return }   // turned off meanwhile
            Task { @MainActor in
                do {
                    try await manager.restart()
                    if !self.liveStreams.contains(id) { manager.stop() }   // turned off while it started
                } catch {
                    if let view { self.streamStopped(manager, view: view, error: error) }
                }
            }
        }
    }

    func stop() {
        let doStop = { [weak self] in
            guard let self = self else { return }
            self.trackingTimer?.cancel()
            self.trackingTimer = nil
            self.resizeDebounceTimer?.cancel()
            self.resizeDebounceTimer = nil
            if let obs = self.spaceObserver {
                NSWorkspace.shared.notificationCenter.removeObserver(obs)
                self.spaceObserver = nil
            }
            if let obs = self.screenObserver {
                NotificationCenter.default.removeObserver(obs)
                self.screenObserver = nil
            }
            for manager in self.captureManagers { manager.onStopped = nil; manager.stop() }
            self.captureManagers.removeAll()
            self.liveStreams.removeAll()
            self.retries.removeAll()
            for view in self.metalViews { view.isPaused = true }
            for window in self.windows { window.orderOut(nil) }
            self.textureLock.withLock {
                self.viewTextures.removeAll()
                self.gates.removeAll()
            }
            self.didReceiveFirstFrame = false

            if self.didHideSystemUI {
                SystemUIHelper.showMenuBarAndDock()
                self.didHideSystemUI = false
            }
            print("[Overlay] Stopped.")
        }
        if Thread.isMainThread {
            doStop()
        } else {
            DispatchQueue.main.async { doStop() }
        }
    }

    func switchPreset(_ name: String) {
        let wasBeam = isBeamSim
        do {
            try renderer.loadShader(named: name)
            if isBeamSim != wasBeam { Task { @MainActor in self.applyFrameRates() } }
        } catch {
            print("[Overlay] Switch failed: \(error)")
            // Show error to user for custom shaders (compile errors etc.)
            if name.hasPrefix("custom:") {
                DispatchQueue.main.async {
                    let alert = NSAlert()
                    alert.messageText = L("Shader Compile Error")
                    alert.informativeText = "\(error.localizedDescription)"
                    alert.alertStyle = .warning
                    alert.addButton(withTitle: L("OK"))
                    alert.runModal()
                }
            }
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        textureLock.withLock { gates[ObjectIdentifier(view), default: DrawGate()].received(changed: true, at: CACurrentMediaTime()) }
    }

    func draw(in view: MTKView) {
        let viewID = ObjectIdentifier(view)
        let now = CACurrentMediaTime()
        // Only when there is something new to show (DrawGate). A static display sends one picture
        // and goes quiet; its texture stays valid because ScreenCaptureManager holds the buffer.
        let (texture, due) = textureLock.withLock {
            (viewTextures[viewID], gates[viewID, default: DrawGate()].isDue(
                at: now, revision: renderer.revision, continuous: renderer.isAnimated, settle: renderer.afterglowTime))
        }
        guard due, let texture, let drawable = view.currentDrawable else { return }
        textureLock.withLock { gates[viewID]?.drew(at: now) }
        // The desktop scope covers the wallpaper, so it draws opaque: anything left transparent
        // would show the untouched wallpaper straight through the shaded copy of it.
        renderer.render(sourceTexture: texture, to: drawable, viewportSize: view.drawableSize,
                        opaque: isDesktopScope, output: view,
                        framesPerHz: isBeamSim ? beamFramesPerHz(for: view) : 1)
    }

    // MARK: - Child Window Attachment (for TV overlay)

    /// Attach overlay windows as children of a parent window.
    /// This makes clicks pass through the overlay directly to the parent via ignoresMouseEvents,
    /// and the child automatically moves/resizes with the parent — no tracking timer needed.
    @MainActor
    func attachToParentWindow(_ parent: NSWindow) {
        // Stop position tracking — child windows follow parent automatically
        trackingTimer?.cancel()
        trackingTimer = nil

        for window in windows {
            // Reset level — child windows inherit stacking from parent
            window.level = .normal
            parent.addChildWindow(window, ordered: .above)
        }
        print("[Overlay] Attached as child of window \(parent.windowNumber)")
    }

    // MARK: - Window Tracking (off main thread)

    private func startWindowTracking() {
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .userInteractive))
        timer.schedule(deadline: .now(), repeating: .milliseconds(100))
        timer.setEventHandler { [weak self] in
            self?.updateWindowPosition()
        }
        timer.resume()
        self.trackingTimer = timer
    }

    private var lastTrackedFrame: CGRect = .zero

    private func updateWindowPosition() {
        guard trackedWindowID != 0 else { return }

        // Query ONLY the tracked window instead of enumerating every on-screen window —
        // much cheaper when many windows/displays are open.
        let windowList = CGWindowListCopyWindowInfo(.optionIncludingWindow, trackedWindowID) as? [[String: Any]] ?? []

        guard let info = windowList.first,
              let bounds = info[kCGWindowBounds as String] as? [String: CGFloat],
              let x = bounds["X"], let y = bounds["Y"],
              let w = bounds["Width"], let h = bounds["Height"] else {
            DispatchQueue.main.async { self.stop() }
            return
        }

        let cgFrame = CGRect(x: x, y: y, width: w, height: h)
        let changed = cgFrame != lastTrackedFrame

        if changed != trackingIsMoving {
            trackingIsMoving = changed
            let ms = changed ? 33 : 100
            trackingTimer?.schedule(deadline: .now() + .milliseconds(ms), repeating: .milliseconds(ms))
        }

        guard changed else { return }

        let sizeChanged = lastTrackedFrame.size != .zero && cgFrame.size != lastTrackedFrame.size
        lastTrackedFrame = cgFrame

        let nsFrame = Self.cgRectToNS(cgFrame)

        DispatchQueue.main.async { [weak self] in
            guard let self = self,
                  let overlayWindow = self.windows.first else { return }

            overlayWindow.setFrame(nsFrame, display: false, animate: false)
            if let metalView = self.metalViews.first {
                metalView.frame = NSRect(origin: .zero, size: nsFrame.size)
            }
        }

        if sizeChanged {
            scheduleStreamResize(cgFrame: cgFrame)
        }
    }

    private func scheduleStreamResize(cgFrame: CGRect) {
        resizeDebounceTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .userInitiated))
        timer.schedule(deadline: .now() + .milliseconds(150))
        timer.setEventHandler { [weak self] in
            // Reuse the scale the capture actually started with (the window display's
            // backingScaleFactor, or 1 in halfResolution) — not a hardcoded 2×, which stretched
            // or mis-cropped the stream on 1×/scaled displays after a resize.
            let scale = self?.captureManagers.first?.captureScale ?? (AppSettings.shared.halfResolution ? 1 : 2)
            let pw = max(Int(cgFrame.width) * scale, 200)
            let ph = max(Int(cgFrame.height) * scale, 200)
            self?.captureManagers.first?.updateStreamSize(width: pw, height: ph)
        }
        timer.resume()
        resizeDebounceTimer = timer
    }

    enum SetupError: Error, LocalizedError {
        case noMetalDevice
        case noScreen
        case noDesktopWindows
        var errorDescription: String? {
            switch self {
            case .noMetalDevice: return "No Metal GPU found"
            case .noDesktopWindows: return "No retro desktop to filter — activate a theme first"
            case .noScreen: return "No screen found"
            }
        }
    }
}
