import AppKit
import WebKit
import DriveSynth
import AVKit
import AVFoundation
import SkyLightBridge

/// Shows a theme's start on theme activation, as Boot Phases says: nothing, the OS boot (a
/// fullscreen video with sound if the theme defines `splashVideo`, otherwise its `splashScreen`
/// image or the native Welcome), or the machine's firmware first (`boot.firmware`, a BIOS POST
/// one can enter with DEL) and then the OS boot. Covers every display; a click or Escape skips
/// straight to the desktop. Global choice `AppSettings.bootPhaseMode`, per theme `themeBootPhase`.
final class SplashController {

    static let shared = SplashController()
    private var windows: [NSWindow] = []          // main content window + black covers on other screens
    /// Every boot screen is on screen for the same length of time, whether it is a still, a
    /// native draw or a video. They used to run 2.5s, 3s, or however long the clip happened to
    /// be — which ranged from 4.9s (Windows XP) to 23s (Mac OS X), a ninefold spread.
    ///
    /// Five seconds rather than four because three of the six clips already sit there: Mac OS 9
    /// is 5.0s, Windows XP 4.9s, Windows 95 6.0s. Four would have clipped XP's closing pulse,
    /// which runs from 4s to the end. The Windows 95/98 progress bars loop, so cutting them
    /// mid-loop is invisible; Snow Leopard's clip is a still frame throughout.
    static let duration: TimeInterval = 5.0

    private var dismissTimer: Timer?
    /// In every run loop mode: under an open alert the default mode stands still, and the cover
    /// with it, over the very alert that would have to be answered.
    private static func timer(_ wait: TimeInterval, _ block: @escaping (Timer) -> Void) -> Timer {
        let t = Timer(timeInterval: wait, repeats: false, block: block)
        RunLoop.main.add(t, forMode: .common)
        return t
    }
    private var player: AVPlayer?

    private init() {}

    /// Whether a theme has an OS boot of its own to show.
    static func hasOSBoot(_ config: DockThemeConfig) -> Bool {
        config.splashVideo != nil || config.splashScreen != nil || config.splashWelcome == true || config.boot?.os != nil
    }

    /// The Boot Phases this theme plays now.
    static func mode(for theme: ThemeBundle) -> BootPhaseMode {
        BootPhaseMode.effective(AppSettings.shared.bootPhase(for: theme.stableID),
                                hasOS: hasOSBoot(theme.config), hasFirmware: theme.config.boot?.firmware != nil,
                                voiceOver: NSWorkspace.shared.isVoiceOverEnabled,
                                reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    /// Play the boot screen whatever the settings say, and call back exactly once when it is
    /// over — whether it timed out or the user clicked through it. Used by the simulated restart
    /// in Retro Crashes, where the boot screen is part of the act rather than a preference.
    func playForced(for theme: ThemeBundle, firmware: Bool = false, completion: @escaping () -> Void) {
        if !present(theme: theme, completion: completion, firmware: firmware && theme.config.boot?.firmware != nil) { completion() }
    }

    /// Put the boot screen up FIRST, then run `work` behind it.
    ///
    /// A boot screen exists to hide the switch, and it used to run last: the wallpaper had been
    /// swapped, the dock and the desktop icons rebuilt, and only then did it appear. Every one of
    /// those steps was on screen, which is what the flicker between two wallpapers and the black
    /// gaps actually were. Nothing visible may change until the cover is up.
    ///
    /// `work` runs exactly once, on the main thread, on every path: when the boot screen has a
    /// frame on screen, immediately when this theme has no boot screen or the user turned it off,
    /// immediately when an earlier step of the same switch already raised a cover, when the user
    /// clicks the boot screen away, and after a deadline if the video never becomes ready.
    ///
    /// The deadline is not optional. This cover is a full-screen window at `.screenSaver` level
    /// that takes every keystroke and click, so it must never be able to outlive the thing it is
    /// covering — an earlier version without one turned a slow switch into an unusable Mac.
    ///
    /// `soft`: the user changed the theme, so without a boot screen the switch happens in the dark
    /// between two fades (`fade`). A theme coming on by itself at launch does not fade.
    func cover(for theme: ThemeBundle, soft: Bool = false, then work: @escaping () -> Void) {
        // The offer to restart the apps was about the theme that is going: the new one makes its own.
        if soft { SystemTweaksAdapter.withdrawOffer() }
        if soft { caption = String(format: L("Setting up %@\u{2026}"), ThemeManager.displayName(for: theme.name, marker: false)) }
        switch dark {
        case .falling: onceDark(work); return
        case .full: work(); lightsUp(after: Self.settle); return
        case .no, .lifting: break
        }
        // Already covered by an earlier step of this same switch (setActiveTheme raises the
        // cover, then the dockTheme sink asks again). Run behind the cover that is already up.
        if dark == .no, isPresenting || pendingWork != nil { work(); return }

        // One switch, one attempt. When a cover gives up, the work it was holding runs, and that
        // drives the next step of the same switch straight back in here — without this, that step
        // would sit through the whole deadline again.
        if CFAbsoluteTimeGetCurrent() - lastCoverFailure < 5 { work(); return }

        // Not under VoiceOver or Reduce Motion (`mode`): a boot screen is only a picture, and as a
        // full-screen key window above everything it took the focus and every key, a system
        // prompt's too.
        let mode = Self.mode(for: theme)
        guard mode != .desktop else {
            // Not under VoiceOver: a dark screen tells its user nothing and only costs time.
            if soft, ThemeSpaces.shared.showsThemeHere, !NSWorkspace.shared.isVoiceOverEnabled { fade(then: work) } else { work() }
            return
        }

        if !present(theme: theme, completion: nil, onVisible: work, firmware: mode == .full) { work() }
    }

    // MARK: - Fade (a switch without a boot screen)

    /// Down to black, the switch, and up again on the new desktop.
    enum Darkness { case no, falling, full, lifting }
    private(set) var dark = Darkness.no
    static let fadeOut: TimeInterval = 0.25, fadeIn: TimeInterval = 0.4
    /// How long it stays dark after the last step: macOS blends the desktop picture itself, the
    /// windows fly into the Dock, and the desktop's icons and widgets come a moment later.
    static let settle: TimeInterval = 0.6
    /// The longest it waits in the dark for windows to go; they go on being put away in the light.
    static let darkest: TimeInterval = 2
    private var darkSince = Date.distantPast
    private var shades: [CALayer] = []
    /// The one line in the middle of the main screen, part of the black: it comes and goes with it.
    private var caption = "" { didSet { showCaption() } }
    private func showCaption() {
        guard let i = windows.firstIndex(where: { $0.screen == NSScreen.main }) ?? windows.indices.first, shades.indices.contains(i) else { return }
        shades[i].sublayers = [Self.captionLayer(caption, in: shades[i].bounds, scale: windows[i].backingScaleFactor)]
    }
    static func captionLayer(_ text: String, in bounds: CGRect, scale: CGFloat) -> CATextLayer {
        let line = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 17), .foregroundColor: NSColor(white: 1, alpha: 0.8)])
        let size = line.size(), layer = CATextLayer()
        layer.string = line
        layer.alignmentMode = .center
        layer.contentsScale = scale
        layer.frame = CGRect(x: 0, y: (bounds.midY - size.height / 2).rounded(), width: bounds.width, height: ceil(size.height))
        return layer
    }
    private var screenObserver: NSObjectProtocol?

    /// Runs `step` once the screen is dark, after the steps already waiting for that; at once when
    /// no fade is on its way down.
    func onceDark(_ step: @escaping () -> Void) {
        guard dark == .falling else { step(); return }
        let before = pendingWork
        pendingWork = { before?(); step() }
    }

    private func fade(then work: @escaping () -> Void) {
        pendingWork = work
        dismissTimer?.invalidate(); dismissTimer = nil
        if dark == .no { raiseShades(opacity: 0) }   // else picked again while it was getting light: down from there
        windows.forEach { $0.ignoresMouseEvents = false }
        dark = .falling
        shade(to: 1, in: Self.fadeOut)
        // Escape ends the fade as it ends a boot screen: a held key, as the shades never take the keyboard.
        HeldKeys.hold("fade", keys: [.escape], staysOnSwitch: true) { [weak self] _ in self?.dismiss() }
        dismissTimer = Self.timer(Self.fadeOut) { [weak self] _ in
            guard let self, self.dark == .falling else { return }
            self.dark = .full
            self.darkSince = Date()
            self.runPendingWork()
            self.lightsUp(after: Self.settle)
        }
    }

    /// Whether Escape is down now, asked of the keyboard itself (tests leave the user's alone).
    static var escapeDown: () -> Bool = {
        NSClassFromString("XCTestCase") == nil && CGEventSource.keyState(.hidSystemState, key: CGKeyCode(NavKey.escape.keyCodes[0]))
    }

    /// The held key is heard only once the main thread is free, and it builds the new desktop for
    /// most of the dark: so the key is watched beside it, and the shades go through the WindowServer.
    private func watchEscape() {
        let generation = watchdogGeneration, ids = windows.map { UInt32($0.windowNumber) }
        var wasUp = false   // one still down from closing a menu does not count
        func tick() {
            Self.watchdogQueue.asyncAfter(deadline: .now() + 0.03) { [weak self] in
                guard let self, generation == self.watchdogGeneration else { return }
                let down = Self.escapeDown()
                guard down, wasUp else { wasUp = wasUp || !down; tick(); return }
                for wid in ids { skb_order_out(wid) }
                print("[Splash] Escape ended the fade")
                DispatchQueue.main.async { if generation == self.watchdogGeneration { self.dismiss() } }
            }
        }
        tick()
    }

    private func lightsUp(after wait: TimeInterval) {
        dismissTimer?.invalidate()
        dismissTimer = Self.timer(wait) { [weak self] _ in
            guard let self, self.dark == .full else { return }
            // The Mac's Dock restarted by the switch brings the windows back: dark until they are away again.
            if MinimizedWindowTracker.shared.isClearing, Date().timeIntervalSince(self.darkSince) < Self.darkest { self.lightsUp(after: 0.1); return }
            self.dark = .lifting
            self.windows.forEach { $0.ignoresMouseEvents = true }   // the new desktop can be used while it comes up
            self.shade(to: 0, in: Self.fadeIn)
            self.dismissTimer = Self.timer(Self.fadeIn) { [weak self] _ in self?.dismiss() }
        }
    }

    /// Never key and never in front of the user's app: only black over every screen.
    private func raiseShades(opacity: Float) {
        // Tests run the steps without darkening the Mac's own screens.
        for screen in NSClassFromString("XCTestCase") == nil ? NSScreen.screens : [] {
            let win = bootWindow(screen.frame, opaque: false)
            win.backgroundColor = .clear
            win.hasShadow = false
            win.setAccessibilityElement(false)
            let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
            view.wantsLayer = true
            let shade = CALayer()
            shade.backgroundColor = NSColor.black.cgColor
            shade.frame = view.bounds
            shade.opacity = opacity
            view.layer?.addSublayer(shade)
            win.contentView = view
            win.orderFrontRegardless()
            windows.append(win)
            shades.append(shade)
        }
        showCaption()
        armWatchdog()
        watchEscape()
        // A theme can change the display's resolution (the notch): the shades follow it.
        screenObserver = screenObserver ?? NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self, self.dark != .no, self.windows.map(\.frame) != NSScreen.screens.map(\.frame) else { return }
            let old = self.windows, now = self.shades.first?.opacity ?? 1
            self.windows.removeAll(); self.shades.removeAll()
            self.raiseShades(opacity: now)
            old.forEach { $0.orderOut(nil) }
            if self.dark == .full { self.lightsUp(after: Self.settle) }
        }
    }

    /// By the window server's clock (Core Animation), so it stays even while the main thread builds the desktop.
    private func shade(to end: Float, in seconds: TimeInterval) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for s in shades {
            let a = CABasicAnimation(keyPath: "opacity")
            a.fromValue = s.presentation()?.opacity ?? s.opacity
            a.toValue = end
            a.duration = seconds
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            s.opacity = end
            s.add(a, forKey: "shade")
        }
        CATransaction.commit()
        CATransaction.flush()
    }

    /// The switch waiting behind a cover that is still being raised.
    private var pendingWork: (() -> Void)?

    /// The app in front before the boot screen took the keyboard.
    private var cameFrom: NSRunningApplication?

    /// When a boot screen last failed to become ready in time.
    private var lastCoverFailure: CFAbsoluteTime = 0

    /// Runs the waiting switch, at most once.
    private func runPendingWork() {
        let work = pendingWork
        pendingWork = nil
        work?()
    }

    /// True while a boot screen is on screen.
    var isPresenting: Bool { !windows.isEmpty || !retiring.isEmpty }

    /// One number per presentation. Every callback that arrives later (a video turning ready, its
    /// deadline, a page message) checks it, so an old boot screen can never touch a newer one:
    /// two quick theme switches used to let the first one's timeout stop the second one's video
    /// and run its switch.
    private var generation = 0

    /// The firmware phase's windows, kept up until the OS phase has its own on screen, so the
    /// desktop never shows between the two.
    private var retiring: [NSWindow] = []

    /// Builds and starts the boot screen. Returns false when the theme has no boot screen at
    /// all, so a caller can carry on rather than wait for nothing. The settings gates live in
    /// `cover`; `playForced` deliberately bypasses them.
    @discardableResult
    /// `onVisible` is the work that has to wait until the boot screen is actually on screen.
    private func present(theme: ThemeBundle, completion: (() -> Void)?,
                         onVisible: (() -> Void)? = nil, firmware: Bool = false) -> Bool {
        guard let screen = NSScreen.main else { return false }
        // Clear a boot screen that is still up BEFORE arming the callback. Each display method
        // used to call `dismiss()` as its own first statement, which fired and cleared the
        // completion that had just been assigned — so `playForced` reported "done" at the START
        // of the boot screen instead of at its end, and Retro Crashes' simulated restart brought
        // the desktop back while the boot video was still playing.
        dismiss()
        onFinish = completion
        p120 = P120.applies(to: theme)
        firmwareRan = false

        // A Mac's firmware phase is its chime over the grey screen the OS boot starts on.
        if firmware, theme.config.boot?.firmware == "chime" {
            SoundEngine.shared.playPreview(MacChime.buffer)
            return presentOS(theme: theme, on: screen, onVisible: onVisible)
        }
        if firmware, let profile = theme.config.boot?.firmware {
            pendingWork = onVisible
            showFirmware(profile, theme: theme, on: screen)
            return true
        }
        return presentOS(theme: theme, on: screen, onVisible: onVisible)
    }

    /// The OS phase: a text-mode boot (NT), the boot video, the Welcome or the picture.
    @discardableResult
    /// `afterText`: the text-mode boot has run, the theme's video (NT's start-up screen) follows.
    private func presentOS(theme: ThemeBundle, on screen: NSScreen, onVisible: (() -> Void)?, afterText: Bool = false) -> Bool {
        if !afterText, let os = theme.config.boot?.os {
            pendingWork = onVisible
            bootTheme = theme
            showPage(["os": os], on: screen)
            return true
        }
        // Prefer a boot video (played fullscreen with sound) when present. Through the same
        // confinement as every other theme file: a path out of the bundle is no boot video.
        if let videoFile = theme.config.splashVideo {
            if let url = theme.rootResource(videoFile) {
                // Assigned after the `dismiss()` above, so retiring the previous cover cannot
                // flush this one's work. A video is the only path that has to wait.
                pendingWork = onVisible
                showVideo(url: url, on: screen)
                return true
            }
        }
        // Classic "Welcome to Macintosh" boot screen (System 6), drawn natively.
        if theme.config.splashWelcome == true {
            ThemeManager.shared.registerThemeFonts(of: theme)   // Chicago, for its text
            showWelcome(on: screen)
            onVisible?()   // drawn natively: on screen the moment it is ordered in
            return true
        }
        // Fall back to the image splash.
        guard let splashURL = theme.rootResource(theme.config.splashScreen),
              let image = NSImage(contentsOf: splashURL) else { onFinish = nil; return false }
        show(image: image, on: screen, fullscreen: theme.config.splashFullscreen == true)
        onVisible?()   // a still is on screen the moment it is ordered in
        return true
    }

    /// Called once when the boot screen ends, for callers that are waiting on it.
    private var onFinish: (() -> Void)?

    /// Borderless boot window that can become key so keystrokes reach BootDismissView.
    private final class BootWindow: NSWindow {
        override var canBecomeKey: Bool { true }
    }

    private func bootWindow(_ frame: NSRect, opaque: Bool) -> NSWindow {
        let win = BootWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        win.level = .screenSaver
        win.isOpaque = opaque
        win.backgroundColor = .black
        win.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        win.ignoresMouseEvents = false   // a click skips straight to the desktop
        return win
    }

    /// Top-level content view that dismisses the boot screen on a mouse click / key (skip to desktop).
    private func dismissView(_ frame: NSRect, content: NSView?) -> BootDismissView {
        let v = BootDismissView(frame: frame)
        v.onDismiss = { [weak self] in self?.dismiss() }
        if let content = content {
            content.frame = v.bounds
            content.autoresizingMask = [.width, .height]
            v.addSubview(content)
        }
        return v
    }

    /// Black, click-to-dismiss cover windows on every screen except the main one.
    private func addCoverScreens(except main: NSScreen) {
        for scr in NSScreen.screens where scr.frame != main.frame {
            let win = bootWindow(scr.frame, opaque: true)
            win.contentView = dismissView(NSRect(origin: .zero, size: scr.frame.size), content: nil)
            win.orderFrontRegardless()
            windows.append(win)
        }
    }

    /// Show the main window key + first-responder so it also receives key events.
    private func present(_ win: NSWindow, dismissView: NSView) {
        windows.append(win)
        if !NSApp.isActive { cameFrom = NSWorkspace.shared.frontmostApplication }
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
        win.makeFirstResponder(dismissView)
        retiring.forEach { $0.orderOut(nil) }
        retiring.removeAll()
        armWatchdog()
    }

    // MARK: - Watchdog

    /// The cover is a full-screen key window at `.screenSaver` level. If the main thread stops
    /// answering while it is up (a switch waiting on a Finder that is being relaunched, an
    /// Apple event that never returns), no click and no Escape can reach `dismiss()`, and the
    /// Mac looks dead. A thread that is not the main thread watches for exactly that and takes
    /// the cover off through the WindowServer directly; `dismiss()` finishes the rest when the
    /// main thread comes back.
    private var watchdogGeneration = 0
    private var mainThreadHeartbeat = 0
    private static let watchdogQueue = DispatchQueue(label: "com.retromac.splash.watchdog", qos: .userInteractive)

    private func armWatchdog() {
        watchdogGeneration += 1
        let generation = watchdogGeneration
        let ids = windows.map { UInt32($0.windowNumber) }
        var lastSeen = mainThreadHeartbeat
        var stalledFor = 0
        func tick() {
            Self.watchdogQueue.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let self else { return }
                // Read on the watchdog thread; written on main. Torn reads only cost a beat.
                if generation != self.watchdogGeneration { return }   // the cover changed or came down
                if self.mainThreadHeartbeat != lastSeen { lastSeen = self.mainThreadHeartbeat; stalledFor = 0 }
                else { stalledFor += 1 }
                if stalledFor >= 4 {
                    print("[Splash] main thread unresponsive for \(stalledFor) s under the boot screen — taking the cover off")
                    for wid in ids { skb_order_out(wid) }
                    return
                }
                DispatchQueue.main.async { self.mainThreadHeartbeat &+= 1 }
                tick()
            }
        }
        DispatchQueue.main.async { [weak self] in self?.mainThreadHeartbeat &+= 1 }
        tick()
    }

    /// Kept alive so `isReadyForDisplay` can be observed until the first frame exists.
    private var readyObservation: NSKeyValueObservation?

    private func showVideo(url: URL, on screen: NSScreen) {
        let frame = screen.frame
        let win = bootWindow(frame, opaque: true)
        win.hasShadow = false

        let player = AVPlayer(url: url)
        // AVPlayerLayer rather than AVPlayerView: it is the lighter of the two and, more to the
        // point, it says when it can actually draw. AVPlayerView does not expose that.
        let videoLayer = AVPlayerLayer(player: player)
        videoLayer.videoGravity = .resizeAspect   // until the clip's size is known; see `aspectFillRect`
        videoLayer.frame = NSRect(origin: .zero, size: frame.size)
        videoLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        // The Pentium 120 (Lastenheft 63, A16): the logo as the VGA monitor showed it, 4:3 in the
        // middle with black at the sides (the clip is the 4:3 screen widened), and the long boot
        // of B02 after a full POST: 19 s from the logo to the desktop, the strip moving on.
        let p120 = self.p120
        let duration = p120 && firmwareRan && !AppSettings.shared.bios.quickPOST ? Win95PC.applied.osStart : Self.duration
        if p120 {
            let w = min(frame.width, frame.height * 4 / 3), h = w * 3 / 4
            videoLayer.videoGravity = .resize
            videoLayer.frame = NSRect(x: (frame.width - w) / 2, y: (frame.height - h) / 2, width: w, height: h)
            videoLayer.autoresizingMask = []
        }
        if duration > 6 {
            // The logo stands still after half a second and the strip repeats every 2 s, so the
            // last two seconds loop without a seam (no restart of the clip, no frozen frame).
            loopObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime,
                                                                  object: player.currentItem, queue: .main) { [weak player] _ in
                player?.seek(to: CMTime(value: 4, timescale: 1), toleranceBefore: .zero, toleranceAfter: .zero)
                player?.play()
            }
        }
        let host = NSView(frame: NSRect(origin: .zero, size: frame.size))
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.black.cgColor
        host.layer?.addSublayer(videoLayer)
        let dv = dismissView(NSRect(origin: .zero, size: frame.size), content: host)
        win.contentView = dv
        self.player = player

        // The boot window is opaque black and used to be ordered in the instant it was built,
        // while the player still had nothing to draw. Measured on a real theme switch, that gap
        // was 1.1s to 1.4s of full-screen black between the new wallpaper and the boot screen.
        // The player itself is ready in ~110ms; the rest is the main thread rebuilding the dock,
        // the desktop icons and the widgets.
        //
        // So nothing is ordered in until there is a frame to show. It is NOT presented invisibly:
        // this window sits at .screenSaver level, becomes key and takes mouse events, so a
        // transparent one is an invisible full-screen click trap the moment the reveal is late —
        // which is exactly what a blocked main thread produces. An unbuilt window traps nothing.
        player.play()

        let gen = generation
        var settled = false
        let reveal: () -> Void = { [weak self] in
            guard let self, !settled, gen == self.generation else { return }
            settled = true
            self.readyObservation = nil
            self.addCoverScreens(except: screen)
            self.present(win, dismissView: dv)
            // The clock starts when the boot screen becomes visible, not when it was built, so
            // waiting for the first frame cannot shorten it.
            //
            // No dismiss-on-end observer: a clip shorter than `duration` holds its last frame so
            // every boot screen lasts the same time, and a longer one is cut. Both are deliberate.
            self.dismissTimer = Self.timer(duration) { [weak self] _ in
                self?.dismiss()
            }
            #if DEBUG
            P120.qa("boot video shown for \(duration) s")
            #endif
            // M02: from the logo's graphics to the desktop's 800 × 600 the monitor loses the
            // picture for 700 ms, within the phase rather than on top of it.
            if p120 {
                DispatchQueue.main.asyncAfter(deadline: .now() + duration - 0.7) { [weak self] in
                    guard let self, gen == self.generation else { return }
                    self.player?.pause(); videoLayer.isHidden = true
                }
            }
            self.runPendingWork()
        }
        // The video never became ready. Drop the boot screen rather than show a black one, and
        // let the switch proceed uncovered — waiting longer would only stall it further.
        let giveUp: () -> Void = { [weak self] in
            guard let self, !settled, gen == self.generation else { return }
            settled = true
            print("[Splash] Boot video was not ready in time — switching without it")
            self.lastCoverFailure = CFAbsoluteTimeGetCurrent()
            // Ends this presentation whole: its player, a firmware phase still up, the switch
            // waiting behind it, and a caller waiting for the end (the crash restart).
            self.dismiss()
        }
        readyObservation = videoLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { layer, _ in
            guard layer.isReadyForDisplay else { return }
            DispatchQueue.main.async {
                if !p120, let size = player.currentItem?.presentationSize,
                   Self.aspectFillRect(content: size, in: frame.size) != nil {
                    layer.videoGravity = .resizeAspectFill
                }
                reveal()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: giveUp)
    }

    /// Where a boot screen goes to fill the display without black bars, cut at its sides — or nil
    /// to keep the bars. Only the sides are ever cut, because the progress bars and copyright
    /// lines sit at the top and bottom: a 16:9 clip on a 16:10 display loses under 8 % a side to
    /// its plain background, while a 4:3 clip on any wide display keeps its bars.
    static func aspectFillRect(content: NSSize, in bounds: NSSize) -> NSRect? {
        guard content.width > 0, content.height > 0, bounds.width > 0, bounds.height > 0 else { return nil }
        let a = content.width / content.height, b = bounds.width / bounds.height
        guard a >= b, a / b <= 1.17 else { return nil }
        let scale = max(bounds.width / content.width, bounds.height / content.height)
        let size = NSSize(width: content.width * scale, height: content.height * scale)
        return NSRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2,
                      width: size.width, height: size.height)
    }

    private func show(image: NSImage, on screen: NSScreen, fullscreen: Bool) {
        let frame: NSRect
        if fullscreen {
            frame = screen.frame                       // fill the whole display (e.g. Win 98 boot)
        } else {
            // Centered box, up to ~640pt wide, keeping aspect ratio
            let maxW: CGFloat = 640
            let scale = min(1, maxW / image.size.width)
            let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
            frame = NSRect(x: screen.frame.midX - size.width / 2,
                           y: screen.frame.midY - size.height / 2,
                           width: size.width, height: size.height)
        }

        let win = bootWindow(frame, opaque: true)
        win.hasShadow = !fullscreen

        let fill = fullscreen ? Self.aspectFillRect(content: image.size, in: frame.size) : nil
        let iv = NSImageView(frame: fill ?? NSRect(origin: .zero, size: frame.size))
        iv.image = image
        iv.imageScaling = .scaleProportionallyUpOrDown
        iv.animates = true      // boot screens may be animated GIFs (Windows Me is)
        let holder = NSView(frame: NSRect(origin: .zero, size: frame.size))   // clips a filled picture
        holder.addSubview(iv)
        let dv = dismissView(NSRect(origin: .zero, size: frame.size), content: holder)
        win.contentView = dv

        addCoverScreens(except: screen)
        present(win, dismissView: dv)

        dismissTimer = Self.timer(Self.duration) { [weak self] _ in
            self?.dismiss()
        }
    }

    // MARK: - Firmware and text-mode OS boot (Resources/Widgets/Boot/Boot.html)

    /// The page on screen now, so `dismiss()` can take its message handler off again.
    private var page: WKWebView?
    /// The theme whose next boot step follows the page on screen.
    private var bootTheme: ThemeBundle?

    /// Windows 95's Pentium 120 profile for this boot (Lastenheft 63), and whether its POST ran.
    private var p120 = false
    private var firmwareRan = false
    private var loopObserver: NSObjectProtocol?

    private func showFirmware(_ profile: String, theme: ThemeBundle, on screen: NSScreen) {
        bootTheme = theme
        firmwareRan = true
        showPage(["firmware": profile], on: screen)
    }

    /// One boot page in a cover window: a BIOS POST (and its setup) or an OS loader in text
    /// mode. Nothing is ordered in until the page says it has drawn; if it never does, the
    /// firmware gives way to the OS phase and an OS page to the desktop.
    private func showPage(_ query: [String: String], on screen: NSScreen) {
        guard let resources = Bundle.main.resourceURL, let pageURL = Self.bootPageURL(resources: resources, query: query)
        else { dismiss(); return }
        let frame = screen.frame
        let gen = generation
        let isFirmware = query["firmware"] != nil
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()   // an edited page is never served from a cache
        var data = BootHostData.current(p120: p120)
        data["bios"] = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(AppSettings.shared.bios)))
        if let json = try? JSONSerialization.data(withJSONObject: data), let text = String(data: json, encoding: .utf8) {
            cfg.userContentController.addUserScript(WKUserScript(source: "window.BOOT = \(text);",
                                                                 injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        var shown = false
        let handler = BootPageHandler { [weak self] msg in
            guard let self, gen == self.generation else { return }
            switch msg["type"] as? String {
            case "ready":
                guard !shown, let win = self.pageWindow else { return }
                shown = true
                self.addCoverScreens(except: screen)   // the firmware's covers go once these are up
                self.present(win, dismissView: self.page ?? win.contentView!)
                #if DEBUG
                P120.qa("boot page ready firmware=\(isFirmware)")
                #endif
                // M01: a cold Trinitron degausses as the POST comes up; a virtual restart's is warm.
                if isFirmware, self.p120, !P120Windows.shared.restarting { SoundEngine.shared.playEvent(P120.degauss) }
                self.runPendingWork()
            case "done":
                if let theme = self.bootTheme { self.nextPhase(theme, on: screen, afterText: !isFirmware) } else { self.dismiss() }
            case "skip":
                #if DEBUG
                P120.qa("boot page skipped by \(msg["why"] ?? "?")")
                #endif
                self.dismiss()
            case "save":
                if let raw = msg["bios"], let json = try? JSONSerialization.data(withJSONObject: raw),
                   let prefs = try? JSONDecoder().decode(BIOSPrefs.self, from: json) { AppSettings.shared.bios = prefs }
            case "floppy":
                var drive = AppSettings.shared.sounds.drive
                drive.profile = DS_PROFILE_FLOPPY35
                DispatchQueue.global(qos: .userInitiated).async {
                    let buffer = DriveModule.previewBuffer(drive)
                    DispatchQueue.main.async { SoundEngine.shared.playEvent(buffer) }
                }
            case "error":
                print("[Boot] page: \(msg["message"] ?? "")")
            default: break
            }
        }
        cfg.userContentController.add(handler, name: "boot")
        let web = BootWebView(frame: NSRect(origin: .zero, size: frame.size), configuration: cfg)
        // The page has no time limit (the setup waits for the user) and takes every key: if its
        // web process dies, nothing could end it any more.
        handler.onTerminate = { [weak self] in
            guard let self, gen == self.generation else { return }
            print("[Splash] Boot page's web process ended")
            self.dismiss()
        }
        web.navigationDelegate = handler
        pageHandler = handler
        web.setValue(false, forKey: "drawsBackground")
        let win = bootWindow(frame, opaque: true)
        win.hasShadow = false
        win.contentView = web
        page = web
        pageWindow = win
        // The page reads ../../Fonts, so the whole Resources folder is readable to it.
        web.loadFileURL(pageURL, allowingReadAccessTo: resources.absoluteURL)
        // WebKit stuck: the firmware gives way to the OS phase, an OS page to the desktop.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            guard let self, gen == self.generation, !shown else { return }
            print("[Splash] Boot page did not draw in time")
            if let theme = self.bootTheme { self.nextPhase(theme, on: screen, afterText: !isFirmware) } else { self.dismiss() }
        }
    }
    private var pageWindow: NSWindow?
    private var pageHandler: BootPageHandler?   // the web view holds its navigation delegate weakly

    /// The boot page with its query, always an absolute file URL: the bundle's resource URL can
    /// be relative to its base, and WebKit throws (not returns) on a URL that is no file URL.
    static func bootPageURL(resources: URL, query: [String: String]) -> URL? {
        guard var parts = URLComponents(url: resources.appendingPathComponent("Widgets/Boot/Boot.html").absoluteURL,
                                        resolvingAgainstBaseURL: true) else { return nil }
        parts.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        return parts.url.flatMap { $0.isFileURL ? $0 : nil }
    }

    /// From the firmware to the OS boot without uncovering the desktop in between: the
    /// firmware's windows stay until the OS phase has its own up.
    private func nextPhase(_ theme: ThemeBundle, on screen: NSScreen, afterText: Bool = false) {
        generation += 1                       // the page's late messages no longer count
        page?.configuration.userContentController.removeScriptMessageHandler(forName: "boot")
        page = nil; pageWindow = nil; pageHandler = nil; bootTheme = nil
        retiring += windows
        windows.removeAll()
        dismissTimer?.invalidate(); dismissTimer = nil
        let work = pendingWork; pendingWork = nil
        work?()                               // normally ran already, when the POST was drawn
        if !presentOS(theme: theme, on: screen, onVisible: nil, afterText: afterText) { dismiss() }
    }

    /// Classic Mac boot screen: the "Welcome to Macintosh" dialog box on a grey desktop, drawn
    /// natively (ported from metamage_1's Welcome demo — happy Mac icon + text in a dBoxProc frame).
    private func showWelcome(on screen: NSScreen) {
        let frame = screen.frame
        let win = bootWindow(frame, opaque: true)
        win.hasShadow = false
        let content = WelcomeSplashView(frame: NSRect(origin: .zero, size: frame.size))
        let dv = dismissView(NSRect(origin: .zero, size: frame.size), content: content)
        win.contentView = dv
        addCoverScreens(except: screen)
        present(win, dismissView: dv)
        // The tube comes up once, out of the window's black (concept 79). A restart from Retro
        // Crashes also plays with Reduce Motion on, so it is asked here too.
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            content.wantsLayer = true
            let warmUp = CABasicAnimation(keyPath: "opacity")
            warmUp.fromValue = 0.2; warmUp.toValue = 1; warmUp.duration = 0.6
            warmUp.timingFunction = CAMediaTimingFunction(name: .easeOut)
            content.layer?.add(warmUp, forKey: "warmUp")
        }
        dismissTimer = Self.timer(Self.duration) { [weak self] _ in self?.dismiss() }
    }

    func dismiss() {
        #if DEBUG
        if isPresenting { P120.qa("boot cover down") }
        #endif
        generation += 1
        dark = .no
        HeldKeys.release("fade")
        shades.removeAll()
        if let o = screenObserver { NotificationCenter.default.removeObserver(o); screenObserver = nil }
        readyObservation = nil
        watchdogGeneration += 1
        page?.configuration.userContentController.removeScriptMessageHandler(forName: "boot")
        page = nil; pageWindow = nil; pageHandler = nil; bootTheme = nil
        retiring.forEach { $0.orderOut(nil) }
        retiring.removeAll()
        // The cover comes down FIRST, whatever ended it. A switch still waiting behind it runs
        // right after, on the next turn of the run loop: it used to run before the windows were
        // ordered out, so a click on the boot screen sat through the whole switch with the
        // cover up — and a switch that blocked left the Mac looking dead.
        dismissTimer?.invalidate(); dismissTimer = nil
        player?.pause(); player = nil
        if let o = loopObserver { NotificationCenter.default.removeObserver(o); loopObserver = nil }
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
        // The app that was in front gets the keyboard back. Left with RetroMac in front and no
        // window of its own to type into, the keys — VoiceOver's among them — went nowhere.
        if let back = cameFrom {
            cameFrom = nil
            let ownTitled = NSApp.windows.contains { $0.isVisible && $0.styleMask.contains(.titled) }
            if NSApp.isActive, !ownTitled, !back.isTerminated { back.activate() }
        }
        // Nil first, then call: exactly once, and safe if the callback dismisses us again.
        let finished = onFinish
        onFinish = nil
        let work = pendingWork
        pendingWork = nil
        if work != nil || finished != nil {
            DispatchQueue.main.async { work?(); finished?() }
        }
    }
}

/// The classic "Welcome to Macintosh" boot screen: a happy-Mac dialog box on a 50% grey desktop.
final class WelcomeSplashView: NSView {
    override var isFlipped: Bool { true }

    private static let grayFill: NSColor = {
        let img = NSImage(size: NSSize(width: 2, height: 2))
        img.lockFocus()
        NSColor.white.setFill(); NSRect(x: 0, y: 0, width: 2, height: 2).fill()
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: 1, height: 1).fill(); NSRect(x: 1, y: 1, width: 1, height: 1).fill()
        img.unlockFocus()
        return NSColor(patternImage: img)
    }()

    override func draw(_ dirtyRect: NSRect) {
        Self.grayFill.setFill(); bounds.fill()                      // 50% grey desktop

        let bw: CGFloat = 480, bh: CGFloat = 128
        let box = NSRect(x: (bounds.width - bw) / 2, y: (bounds.height - bh) * 0.28, width: bw, height: bh)
        NSColor.white.setFill(); box.fill()
        NSColor.black.setStroke()
        let outer = NSBezierPath(rect: box); outer.lineWidth = 2; outer.stroke()          // dBoxProc double frame
        let inner = NSBezierPath(rect: box.insetBy(dx: 4, dy: 4)); inner.lineWidth = 1; inner.stroke()

        drawHappyMac(in: NSRect(x: box.minX + 30, y: box.midY - 32, width: 64, height: 64))

        let text = "Welcome to Macintosh."
        let font = NSFont(name: "Chicago12-Medium", size: 24) ?? NSFont.boldSystemFont(ofSize: 24)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
        let size = (text as NSString).size(withAttributes: attrs)
        (text as NSString).draw(at: NSPoint(x: box.minX + 118, y: box.midY - size.height / 2), withAttributes: attrs)
    }

    /// Compact-Macintosh happy face, drawn on a 32-unit grid scaled into `r` (black on the box).
    private func drawHappyMac(in r: NSRect) {
        let s = r.width / 32
        func P(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: r.minX + x * s, y: r.minY + y * s) }
        func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect { NSRect(x: r.minX + x * s, y: r.minY + y * s, width: w * s, height: h * s) }
        NSColor.black.setStroke(); NSColor.black.setFill()
        let body = NSBezierPath(roundedRect: rect(5, 1, 22, 30), xRadius: 3 * s, yRadius: 3 * s); body.lineWidth = 1.6 * s; body.stroke()   // computer
        let screen = NSBezierPath(rect: rect(8, 4, 16, 13)); screen.lineWidth = 1.4 * s; screen.stroke()                                    // screen
        rect(11, 8, 2.4, 2.4).fill(); rect(18.6, 8, 2.4, 2.4).fill()                                                                         // eyes
        let smile = NSBezierPath(); smile.lineWidth = 1.4 * s; smile.lineCapStyle = .round                                                   // smile
        smile.move(to: P(12, 12.5)); smile.curve(to: P(20, 12.5), controlPoint1: P(14.5, 15), controlPoint2: P(17.5, 15)); smile.stroke()
        let slot = NSBezierPath(); slot.lineWidth = 1.4 * s; slot.move(to: P(10, 21)); slot.line(to: P(22, 21)); slot.stroke()               // floppy slot
    }
}

/// Covers the boot screen; any mouse click or key dismisses it and skips to the desktop.
private final class BootDismissView: NSView {
    var onDismiss: (() -> Void)?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func mouseDown(with event: NSEvent) { onDismiss?() }
    override func rightMouseDown(with event: NSEvent) { onDismiss?() }
    override func keyDown(with event: NSEvent) { onDismiss?() }
    /// Claim every click for ourselves: AVPlayerView (video splash) swallows mouse
    /// events even with controlsStyle == .none, so without this the skip-click never
    /// reached us on the WinXP / Win98 / Mac boot videos.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let p = superview.map { convert(point, from: $0) } ?? point
        return bounds.contains(p) ? self : nil
    }
}
