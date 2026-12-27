import AppKit
import AVKit
import MetalKit
import CoreVideo
import CoreImage
import WebKit

final class TVBrowserWindow: NSObject {
    private var window: NSWindow?
    private var savedFrame: NSRect?   // non-nil while in manual full-screen
    private weak var fullscreenClick: NSClickGestureRecognizer?   // the double-click on the picture
    private var fullscreenHost: (view: NSView, mediaFrame: NSRect)?   // the frame round the picture while it fills the screen
    private var zoomedFrom: NSRect?   // the frame before green, while zoomed
    private var mac9PreCollapseHeight: CGFloat?   // non-nil while Mac OS 9 WindowShade-collapsed
    private var player: AVPlayer?
    private var playerView: AVPlayerView?
    private var webView: WKWebView?
    private var dockWasRunning = false
    /// The player on the Windows taskbar and, minimised, in a themed Dock, like Notepad: RetroMac's
    /// own windows are not another app's, so neither lists them by itself.
    let task = PanelTask()
    static let dockTileID = "__tvplayer__"
    var taskTitle: String { currentBookmark?.name ?? "TV" }
    var isMinimizedToTask: Bool { isOpen && task.minimized }

    // CRT shader
    private var metalDevice: MTLDevice?
    private var renderer: RetroRenderer?
    private var activePresetID: String?

    // Stream mode: AVPlayerItemVideoOutput feeds frames via MTKView
    private var metalView: MTKView?
    private var textureCache: CVMetalTextureCache?
    private var videoOutput: AVPlayerItemVideoOutput?
    /// The newest video picture, drawn again while a moving shader runs on a paused film.
    private var lastFrame: CVMetalTexture?
    private var preview: (frame: CVMetalTexture, size: NSSize, image: NSImage)?

    // Aspect ratio lock: set once from stream's native resolution
    private var aspectRatioLocked = false
    private var presentationSizeObserver: NSKeyValueObservation?

    private enum ContentMode {
        case streamDirect      // Stream with CRT shader (AVPlayer → Metal)
        case streamBasic       // Stream without shader (AVPlayerView)
        case webContent        // Web page via WKWebView
    }
    private var contentMode: ContentMode = .streamBasic
    private var drawCallCount = 0

    // MARK: - Session and frame
    //
    // The playback session (player, Metal output or web view) lives in `media` and outlasts the
    // window around it: switching between the normal window and the theme player, or a theme
    // change, builds a new window around the same view, so sound and picture never restart
    // (Lastenheft Stream-Player F3–F5).

    /// The view that shows the stream; the frame around it comes and goes.
    private var media: NSView?
    private var skin: StreamPlayerSkinView?
    /// This window's own choice of mode, from its context menu; nil = the global setting (F3).
    private var modeOverride: String?
    private var reframing = false
    private(set) var videoSize: NSSize?
    /// Counts opens, so a size report from the previous station cannot reshape the next one (audit 68 P2-07).
    private(set) var openGeneration = 0
    private var stateTimer: Timer?
    private var seekTarget: Double?       // where the newest seek goes, until it has landed
    private var seeking = false
    /// Rewind or Forward held in the theme player: the direction, since when, whether it plays at a
    /// fast rate or seeks step by step, whether it played before, and the place the steps have reached.
    private var scan: (direction: Double, since: Date, byRate: Bool, wasPlaying: Bool, at: Double, timer: Timer)?
    private var themeObserver: NSObjectProtocol?
    private var keyMonitor: Any?
    private var webStatus = ""
    private var webFailed = false
    var isOpen: Bool { window != nil }

    /// The mode this window would wear now: the theme player only where the theme has one (F5).
    private var wantsThemePlayer: Bool { (modeOverride ?? AppSettings.shared.tvWindowMode) == "theme" }
    private var skinType: StreamPlayerSkinView.Type? {
        wantsThemePlayer ? StreamPlayerSkinView.type(forThemeID: ThemeManager.shared.activeTheme?.config.id) : nil
    }

    /// Opens a stream. `mode` "theme" opens the theme player whatever the setting says (the old
    /// explicit TV-tube entries, F6); nil follows the setting.
    func open(bookmark: TVBookmark, mode: String? = nil) {
        close()
        openGeneration += 1
        guard let url = URL(string: bookmark.url) else { return }
        modeOverride = mode

        let screen = Self.targetScreen()
        let size = NSSize(width: min(960, screen.frame.width * 0.6), height: min(640, screen.frame.height * 0.6))

        // Determine effective preset: user's in-window pick > bookmark-specific >
        // active global preset > app default.
        let effectivePresetID: String?
        if let override = windowPresetOverride {
            effectivePresetID = override.isEmpty ? nil : override   // "" = None
        } else if let bookmarkPreset = bookmark.presetID {
            effectivePresetID = bookmarkPreset.isEmpty ? nil : bookmarkPreset
        } else if let appDel = NSApp.delegate as? AppDelegate, appDel.isActive,
                  let globalPreset = appDel.currentPresetName {
            effectivePresetID = PaperLook.forOtherRenderer(globalPreset)
        } else {
            effectivePresetID = PaperLook.forOtherRenderer(AppSettings.shared.defaultPreset)
        }

        // Stop the global overlay — TV renders its own CRT effect inside the window.
        if let appDel = NSApp.delegate as? AppDelegate, appDel.isActive {
            appDel.saveOverlayState()
            appDel.disableAll()
        }
        currentBookmark = bookmark

        if Self.isStreamURL(url) {
            setupStream(url: url, presetID: effectivePresetID, size: size)
        } else {
            setupWebView(url: url, size: size, presetID: effectivePresetID)
        }

        let origin = NSPoint(x: screen.frame.midX - size.width / 2, y: screen.frame.midY - size.height / 2)
        present(contentRect: NSRect(origin: origin, size: size))
        stateTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.pushState() }
        themeObserver = NotificationCenter.default.addObserver(forName: .dockThemeChanged, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.reframe() }   // the theme is applied by then
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, e.window != nil, e.window === self.window else { return e }
            return self.handleKey(e) ? nil : e
        }
    }

    /// Settings › TV's display, else the main screen.
    private static func targetScreen() -> NSScreen {
        let id = AppSettings.shared.tvTubeDisplayID
        return NSScreen.screens.first { id != 0 && $0.displayID == id } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    /// Builds the window around `media`: the theme player where there is one and it is wanted,
    /// else the normal window with the desktop's decoration.
    private func present(contentRect: NSRect) {
        guard let media else { return }
        media.removeFromSuperview()
        skin = nil
        zoomedFrom = nil   // a new frame: green starts from it
        let title = currentBookmark?.name ?? "TV"
        let win: KeyableWindow
        if let type = skinType {
            let s = type.init(media: media)
            s.controls = self
            var size = videoSize.map { s.frameSize(forMedia: fit($0, in: contentRect.size)) } ?? contentRect.size
            size.width = max(size.width, s.minimumSize.width); size.height = max(size.height, s.minimumSize.height)
            let frame = NSRect(x: contentRect.midX - size.width / 2, y: contentRect.midY - size.height / 2,
                               width: size.width, height: size.height)
            win = KeyableWindow(contentRect: frame, styleMask: [.borderless, .resizable, .miniaturizable], backing: .buffered, defer: false)
            win.isOpaque = false; win.hasShadow = true   // a player may cut its corners round (Luna, QuickTime)
            win.minSize = s.minimumSize
            s.frame = NSRect(origin: .zero, size: size); s.autoresizingMask = [.width, .height]
            win.contentView = s
            skin = s
        } else {
            win = KeyableWindow(contentRect: contentRect, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            win.titleVisibility = .hidden
            media.frame = NSRect(origin: .zero, size: contentRect.size)
            media.autoresizingMask = [.width, .height]
            win.contentView = media
            if ["default", "halloween"].contains(RetroFrameTheme.key()) {   // native window chrome: a right-aligned name
                let titleLabel = NSTextField(labelWithString: title)
                titleLabel.font = .systemFont(ofSize: 11, weight: .medium)
                titleLabel.textColor = .secondaryLabelColor
                titleLabel.alignment = .right
                let accessory = NSTitlebarAccessoryViewController()
                accessory.view = titleLabel
                accessory.layoutAttribute = .right
                win.addTitlebarAccessoryViewController(accessory)
            }
            applyBeOSChrome(win, title: title)
            applyMac9Chrome(win, title: title)
            applyWinXPChrome(win, title: title)
            applySystem6Chrome(win, title: title)
            applyNextChrome(win, title: title)
            applySnowLeopardChrome(win, title: title)
        }
        // Double-click the picture: full screen and back. On the picture itself, so it still
        // answers when the picture alone fills the screen; a theme player has its own until then.
        if fullscreenClick?.view !== media {
            let dbl = NSClickGestureRecognizer(target: self, action: #selector(toggleTVFullscreen))
            dbl.numberOfClicksRequired = 2
            dbl.delaysPrimaryMouseButtonEvents = false
            media.addGestureRecognizer(dbl)
            fullscreenClick = dbl
        }
        fullscreenClick?.isEnabled = skin == nil
        // The normal window keeps the film's shape; QuickTime 4 and 5 centre a film narrower than their well.
        if let v = videoSize { win.contentAspectRatio = v }
        (playerView)?.controlsStyle = skin == nil ? .floating : .none   // the player's own buttons only in the normal window
        win.isReleasedWhenClosed = false
        win.backgroundColor = skin == nil && BeLook.host == nil ? .black : .clear
        win.delegate = self
        win.level = NSWindow.Level(rawValue: 25)
        win.collectionBehavior = [.fullScreenPrimary]
        win.title = title
        installContextMenu(on: win)
        win.makeKeyAndOrderFront(nil)
        window = win
        task.opened(win)
        pushState()
    }

    /// `size` scaled into `box`, keeping its shape.
    private func fit(_ size: NSSize, in box: NSSize) -> NSSize {
        guard size.width > 0, size.height > 0 else { return box }
        let k = min(box.width / size.width, box.height / size.height)
        return NSSize(width: (size.width * k).rounded(), height: (size.height * k).rounded())
    }

    /// A new frame around the running session: the mode changed, or the theme did (F4, F5), or
    /// `force`: the media view itself was swapped. The window keeps its place and screen; full
    /// screen is left first and taken up again after.
    private func reframe(force: Bool = false) {
        guard let old = window, media != nil else { return }
        let wasFull = savedFrame != nil
        if wasFull { toggleTVFullscreen() }
        let wantSkin = skinType
        if !force, (wantSkin == nil && skin == nil) || (wantSkin != nil && type(of: skin as Any) == wantSkin.map { $0 as Any.Type }) {
            if wasFull { toggleTVFullscreen() }
            if wantSkin == nil, let t = currentBookmark?.name { old.title = t }   // the same frame: nothing to rebuild
            return
        }
        let rect = old.contentRect(forFrameRect: old.frame)
        reframing = true
        old.delegate = nil
        old.orderOut(nil)
        old.contentView = nil
        old.close()
        reframing = false
        window = nil
        present(contentRect: rect)
        if wasFull { toggleTVFullscreen() }
    }

    // MARK: - State and keyboard

    /// The player's picture of the session, a few times a second (cheap: a handful of reads).
    private func pushState() {
        guard let skin else { return }
        skin.state = playerState
        skin.isFront = window?.isKeyWindow ?? false
    }

    var playerState: StreamPlayerState {
        var st = StreamPlayerState()
        st.title = currentBookmark?.name ?? ""
        st.isWeb = contentMode == .webContent
        if let p = player {
            st.playing = p.timeControlStatus != .paused
            st.volume = p.volume; st.muted = p.isMuted
            // While a seek runs the player still reports the old place: show where it is going.
            st.time = seekTarget ?? (p.currentTime().seconds.isFinite ? p.currentTime().seconds : 0)
            if let item = p.currentItem {
                let ranges = item.seekableTimeRanges.map(\.timeRangeValue)
                if let last = ranges.last, last.duration.seconds.isFinite, last.duration.seconds > 1 {
                    st.range = last.start.seconds...(last.start.seconds + last.duration.seconds)
                }
                if item.status == .failed {
                    st.failed = true
                    st.status = "Cannot play: " + (item.error?.localizedDescription ?? "the stream is not available")
                } else if item.status == .unknown || p.timeControlStatus == .waitingToPlayAtSpecifiedRate {
                    st.status = "Buffering…"
                }
            }
        } else {
            st.status = webStatus; st.failed = webFailed
        }
        return st
    }

    /// Space plays and pauses, the arrows wind and set the volume, Escape leaves full screen.
    private func handleKey(_ e: NSEvent) -> Bool {
        // A page's fields and players take their own keys; only Escape still leaves full screen.
        guard contentMode != .webContent || e.keyCode == 53 else { return false }
        if skin?.handleKey(e) == true { return true }
        switch e.keyCode {
        case 49: togglePlay(); return true                               // space
        case 53: if savedFrame != nil { toggleTVFullscreen(); return true }; return false   // escape
        case 123: step(-10); return true                                 // left
        case 124: step(10); return true                                  // right
        case 126: setVolume(min(1, (player?.volume ?? 1) + 0.1)); return true   // up
        case 125: setVolume(max(0, (player?.volume ?? 1) - 0.1)); return true   // down
        default: return false
        }
    }

    // MARK: - Context menu (channels, shader, window mode)

    private var currentBookmark: TVBookmark?

    func channelMenu() -> NSMenu {
        let chMenu = NSMenu()
        for b in AppSettings.shared.tvBookmarks {
            let it = NSMenuItem(title: b.name, action: #selector(ctxPickChannel(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = b.id.uuidString
            it.state = b.url == currentBookmark?.url ? .on : .off
            chMenu.addItem(it)
        }
        return chMenu
    }

    private func installContextMenu(on win: NSWindow) {
        let menu = NSMenu()
        let chItem = NSMenuItem(title: L("Channel"), action: nil, keyEquivalent: "")
        menu.addItem(chItem)
        menu.setSubmenu(channelMenu(), for: chItem)

        let shMenu = NSMenu()
        let noneItem = NSMenuItem(title: L("None"), action: #selector(ctxPickShader(_:)), keyEquivalent: "")
        noneItem.target = self
        noneItem.representedObject = ""
        noneItem.state = activePresetID == nil ? .on : .off
        shMenu.addItem(noneItem)
        shMenu.addItem(.separator())
        for (category, presets) in PresetRegistry.categorizedPresets where category != .lite {
            for p in presets {
                let it = NSMenuItem(title: p.displayName, action: #selector(ctxPickShader(_:)), keyEquivalent: "")
                it.target = self
                it.representedObject = p.id
                it.state = p.id == activePresetID ? .on : .off
                shMenu.addItem(it)
            }
            shMenu.addItem(.separator())
        }
        let shItem = NSMenuItem(title: L("Shader"), action: nil, keyEquivalent: "")
        menu.addItem(shItem)
        menu.setSubmenu(shMenu, for: shItem)
        menu.addItem(.separator())
        // The two window modes, for this window (F3); the theme player only where the theme has one.
        let normal = NSMenuItem(title: L("Normal Window"), action: #selector(ctxNormalWindow), keyEquivalent: "")
        normal.target = self; normal.state = skin == nil ? .on : .off
        menu.addItem(normal)
        let themeItem = NSMenuItem(title: L("Theme Player"), action: #selector(ctxThemePlayer), keyEquivalent: "")
        themeItem.target = self; themeItem.state = skin != nil ? .on : .off
        let available = StreamPlayerSkinView.type(forThemeID: ThemeManager.shared.activeTheme?.config.id) != nil
        if !available { themeItem.title = L("Theme Player (not for this theme)"); themeItem.action = nil }
        menu.addItem(themeItem)
        menu.addItem(.separator())
        let full = NSMenuItem(title: L(savedFrame == nil ? "Full Screen" : "Exit Full Screen"), action: #selector(toggleTVFullscreen), keyEquivalent: "")
        full.target = self
        menu.addItem(full)
        if webFailed || player?.currentItem?.status == .failed {
            let again = NSMenuItem(title: L("Try Again"), action: #selector(ctxRetry), keyEquivalent: "")
            again.target = self
            menu.addItem(again)
        }
        let closeItem = NSMenuItem(title: L("Close"), action: #selector(ctxClose), keyEquivalent: "")
        closeItem.target = self
        menu.addItem(closeItem)
        // On the frame and every view in it: a web page's own context menu leaves the frame's.
        func attach(_ v: NSView) { if !(v is WKWebView) { v.menu = menu; v.subviews.forEach(attach) } }
        if let cv = win.contentView { attach(cv) }
    }

    @objc private func ctxPickChannel(_ sender: NSMenuItem) {
        guard let idString = sender.representedObject as? String,
              let uuid = UUID(uuidString: idString),
              let bm = AppSettings.shared.tvBookmarks.first(where: { $0.id == uuid }) else { return }
        AppSettings.shared.tvLastBookmarkURL = bm.url
        open(bookmark: bm, mode: modeOverride)
    }

    @objc private func ctxNormalWindow() { modeOverride = "normal"; reframe() }
    @objc private func ctxThemePlayer() { modeOverride = "theme"; reframe() }
    @objc private func ctxRetry() { retry() }
    @objc private func ctxClose() { close() }

    /// Session-scoped shader choice for this window (wins over bookmark/global preset).
    private var windowPresetOverride: String?

    @objc private func ctxPickShader(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        windowPresetOverride = id   // "" = None
        if !id.isEmpty, contentMode == .streamDirect, let r = renderer {
            // Live switch on the running Metal pipeline.
            do {
                try r.loadShader(named: id)
                activePresetID = id
                if let win = window { installContextMenu(on: win) }   // refresh checkmarks
                return
            } catch { print("[TV] Shader switch failed: \(error)") }
        }
        // To or from None: only the render path changes; the player keeps its item, place, volume
        // and pause, a web page stays loaded (audit 68 P2-05).
        guard window != nil, let size = media?.bounds.size, !(id.isEmpty && activePresetID == nil) else { return }
        if contentMode == .webContent {
            setWebOverlay(id)
        } else {
            detachShader()
            playerView?.player = nil; playerView = nil
            if id.isEmpty || !attachShader(presetID: id, size: size) { attachBasicView(size: size) }
            reframe(force: true)
        }
        if let win = window { installContextMenu(on: win) }   // refresh checkmarks
    }

    /// BeOS theme: convert the TV window to a borderless window with a protruding yellow
    /// Lasche (drag to move, click the box to close); the content sits below the tab.
    private func applyBeOSChrome(_ win: NSWindow, title: String) {
        guard RetroFrameTheme.key() == "beos", let content = win.contentView else { return }
        let tab = BeOSTVChromeView.tabH
        let size = win.frame.size
        win.styleMask = [.borderless, .resizable]
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = true
        content.frame = NSRect(x: 0, y: 0, width: size.width, height: size.height - tab)
        content.autoresizingMask = [.width, .height]
        let chrome = BeOSTVChromeView(frame: NSRect(origin: .zero, size: size))
        chrome.wantsLayer = true
        chrome.title = title
        chrome.onClose = { [weak self] in self?.window?.close() }
        chrome.addSubview(content)
        win.contentView = chrome
    }

    /// Mac OS 9 theme: borderless Platinum window — pinstripe title bar with close box left
    /// and collapse (WindowShade) + zoom boxes right; content below.
    private func applyMac9Chrome(_ win: NSWindow, title: String) {
        guard RetroFrameTheme.key() == "macos9", let content = win.contentView else { return }
        let bar = Mac9TVChromeView.barH
        let size = win.frame.size
        win.styleMask = [.borderless, .resizable]
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = true
        content.frame = NSRect(x: 0, y: 0, width: size.width, height: size.height - bar)
        content.autoresizingMask = [.width, .height]
        let chrome = Mac9TVChromeView(frame: NSRect(origin: .zero, size: size))
        chrome.wantsLayer = true
        chrome.title = title
        chrome.onClose = { [weak self] in self?.window?.close() }
        chrome.onCollapse = { [weak self] in self?.toggleMac9Collapse() }
        chrome.onZoom = { [weak self] in self?.toggleTVFullscreen() }
        chrome.addSubview(content)
        win.contentView = chrome
    }

    /// Mac System 6 theme: borderless 1-bit B/W window — racing-stripe title bar, hollow close
    /// box left, no zoom/collapse; content inset below the bar.
    private func applySystem6Chrome(_ win: NSWindow, title: String) {
        let key = RetroFrameTheme.key()
        guard ["macos6", "system7"].contains(key), let content = win.contentView else { return }
        let colour = key == "system7"   // System 7.1 at 256 colours: its own bar, the picture in colour
        let bar = colour ? System7Chrome.barHeight : System6TVChromeView.barH
        let size = win.frame.size
        win.styleMask = [.borderless, .resizable]
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = true
        content.frame = NSRect(x: 0, y: 0, width: size.width, height: size.height - bar)
        content.autoresizingMask = [.width, .height]
        // System 6 is 1-bit B/W → desaturate the TV picture (web page / stream / shader output)
        // so it matches the monochrome theme. Applied to the content layer only, so the crisp
        // black-and-white title bar above is untouched.
        content.wantsLayer = true
        if !colour, let mono = CIFilter(name: "CIColorControls") {
            mono.setValue(0.0, forKey: "inputSaturation")   // grayscale
            mono.setValue(1.1, forKey: "inputContrast")     // slight push toward System 6's high-contrast look
            content.layer?.filters = [mono]
        }
        let chrome = System6TVChromeView(frame: NSRect(origin: .zero, size: size))
        chrome.system7 = colour
        chrome.wantsLayer = true
        chrome.title = title
        chrome.onClose = { [weak self] in self?.window?.close() }
        chrome.onZoom = { [weak self] in self?.toggleTVFullscreen() }
        chrome.addSubview(content)
        win.contentView = chrome
    }

    /// NeXTSTEP theme: borderless NeXT window — black title bar (miniaturize box left, close-X
    /// right), chiseled grey frame; the TV picture sits inside the frame. Reuses the same
    /// `NextWindowFrameView` chrome as the File Viewer and widgets, so it stays pixel-consistent.
    private func applyNextChrome(_ win: NSWindow, title: String) {
        guard RetroFrameTheme.key() == "nextstep", let content = win.contentView else { return }
        let size = win.frame.size
        win.styleMask = [.borderless, .resizable]
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = true
        let chrome = NextWindowFrameView(title: title, onClose: { [weak self] in self?.window?.close() },
                                         onMiniaturize: { [weak self] in self?.miniaturizeNext() })
        chrome.frame = NSRect(origin: .zero, size: size)
        chrome.autoresizingMask = [.width, .height]
        chrome.embed(content)   // positions the content in the framed area, below the title bar
        win.contentView = chrome
    }

    private static let nextMiniID = "retromac.nextstep.tv"

    /// The NeXT miniaturize box: the player leaves the screen for a miniwindow tile, as the File
    /// Viewer does; the stream plays on, and a double-click on the tile brings the same window back.
    private func miniaturizeNext() {
        guard let w = window else { return }
        w.orderOut(nil)
        NextMiniwindowsController.shared.addOwn(id: Self.nextMiniID, title: taskTitle, icon: NSApp.applicationIconImage) { [weak w] in
            NextMiniwindowsController.shared.removeOwn(id: Self.nextMiniID)
            w?.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
        }
    }

    /// Windows XP theme: borderless Luna window — gradient title bar with system icon left
    /// and minimise / maximise / close caption buttons right; content inset by the 4px frame.
    private func applyWinXPChrome(_ win: NSWindow, title: String) {
        guard RetroFrameTheme.key() == "winxp", let content = win.contentView else { return }
        let bar = WinXPTVChromeView.barH, b = WinXPTVChromeView.border
        let size = win.frame.size
        win.styleMask = [.borderless, .resizable]
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = true
        content.frame = NSRect(x: b, y: b, width: size.width - 2 * b, height: size.height - bar - b)
        content.autoresizingMask = [.width, .height]
        let chrome = WinXPTVChromeView(frame: NSRect(origin: .zero, size: size))
        chrome.wantsLayer = true
        chrome.title = title
        chrome.onClose = { [weak self] in self?.window?.close() }
        chrome.onMin = { [weak self] in self?.toggleMac9Collapse() }   // roll up (no taskbar for the float window)
        chrome.onMax = { [weak self] in self?.toggleTVFullscreen() }
        chrome.addSubview(content)
        win.contentView = chrome
    }

    /// The two *What if* desktops in BeOS' look wear the frame of RetroMac's other windows there:
    /// the tab with the host's buttons, which do what the host's do.
    private func applyBeLook(_ win: NSWindow, title: String) {
        guard let host = BeLook.host, let content = win.contentView else { return }
        let chrome = WebAppChromeView(frame: NSRect(origin: .zero, size: win.frame.size), title: title,
                                      iconImage: ThemeManager.shared.activeTheme?.iconResource("tv.png").flatMap { XPAqua.icon(contentsOf: $0) })
        chrome.windowControls = true
        win.styleMask = [.borderless, .resizable, .miniaturizable]
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = false
        chrome.onClose = { [weak self] in self?.window?.close() }
        chrome.onMinimize = { [weak self] in if host == .xp { self?.toggleMac9Collapse() } else { self?.minimizePlayer() } }   // XP: rolls up, as there
        chrome.onZoom = { [weak self] in if host == .xp { self?.toggleTVFullscreen() } else { self?.zoomPlayer() } }
        chrome.embed(content)
        win.contentView = chrome
    }

    private func applySnowLeopardChrome(_ win: NSWindow, title: String) {
        if BeLook.host != nil { applyBeLook(win, title: title); return }
        let key = RetroFrameTheme.key()
        guard key == "snowleopard" || key == "macosx" || key == "xpaqua", let content = win.contentView else { return }
        let aqua = key != "snowleopard"   // 10.0 to 10.4: Aqua's bar, Tiger's metal where the theme has it
        let bar = aqua ? AquaChrome.barHeight : SnowLeopardTVChromeView.barH, b = SnowLeopardTVChromeView.border
        let size = win.frame.size
        win.styleMask = [.borderless, .resizable]
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = true
        content.frame = NSRect(x: b, y: b, width: size.width - 2 * b, height: size.height - bar - b)
        content.autoresizingMask = [.width, .height]
        let chrome = SnowLeopardTVChromeView(frame: NSRect(origin: .zero, size: size))
        chrome.wantsLayer = true
        chrome.aqua = aqua
        chrome.title = title
        chrome.onClose = { [weak self] in self?.window?.close() }
        if key == "xpaqua" {   // Windows XP · Aqua works as XP did
            chrome.onMin = { [weak self] in self?.toggleMac9Collapse() }   // roll up (no taskbar here)
            chrome.onMax = { [weak self] in self?.toggleTVFullscreen() }
        } else {   // Mac OS X: yellow into the Dock, green to the size of what plays
            win.styleMask.insert(.miniaturizable)
            chrome.onMin = { [weak self] in self?.minimizePlayer() }
            chrome.onMax = { [weak self] in self?.zoomPlayer() }
        }
        chrome.addSubview(content)
        win.contentView = chrome
    }

    /// Mac OS 9 WindowShade: roll the TV window up to just the title bar, or restore.
    private func toggleMac9Collapse() {
        guard let win = window else { return }
        // Collapse to the ACTIVE chrome's title-bar height — XP's bar is taller than Mac 9's,
        // so always using Mac9TVChromeView.barH would clip the XP title bar on roll-up.
        let bar: CGFloat
        switch BeLook.host != nil ? "be" : RetroFrameTheme.key() {
        case "be":          bar = BeLook.tabHeight
        case "winxp":       bar = WinXPTVChromeView.barH
        case "snowleopard": bar = SnowLeopardTVChromeView.barH
        case "macosx", "xpaqua": bar = AquaChrome.barHeight
        default:            bar = Mac9TVChromeView.barH
        }
        if let h = mac9PreCollapseHeight {
            var f = win.frame; let top = f.maxY; f.size.height = h; f.origin.y = top - h
            win.setFrame(f, display: true, animate: true)
            mac9PreCollapseHeight = nil
        } else {
            mac9PreCollapseHeight = win.frame.height
            var f = win.frame; let top = f.maxY; f.size.height = bar; f.origin.y = top - bar
            win.setFrame(f, display: true, animate: true)
        }
    }

    /// Manual full-screen: fill the current screen and hide the title bar, keeping the
    /// window's MTKView (CRT shader) as content. Reversible. Used instead of native
    /// full-screen because the TV window floats at an elevated level.
    @objc private func toggleTVFullscreen() {
        guard let win = window, let screen = win.screen ?? NSScreen.main else { return }
        // A drawn frame (the theme player, or the theme's own title bar): the picture alone fills
        // the screen, the frame comes back after.
        if let media, let host = fullscreenHost?.view ?? skin ?? (win.contentView !== media ? win.contentView : nil) {
            if savedFrame == nil {
                savedFrame = win.frame; fullscreenHost = (host, media.frame)
                media.removeFromSuperview(); media.frame = NSRect(origin: .zero, size: screen.frame.size)
                win.contentView = media
                win.setFrame(screen.frame, display: true)
                fullscreenClick?.isEnabled = true
            } else {
                let back = fullscreenHost?.mediaFrame
                media.removeFromSuperview(); host.addSubview(media)
                win.contentView = host
                if let f = savedFrame { win.setFrame(f, display: true) }
                if let back { media.frame = back }
                savedFrame = nil; fullscreenHost = nil
                fullscreenClick?.isEnabled = skin == nil
            }
            installContextMenu(on: win)
            return
        }
        if savedFrame == nil {
            savedFrame = win.frame
            win.styleMask.insert(.fullSizeContentView)
            win.titlebarAppearsTransparent = true
            win.standardWindowButton(.closeButton)?.superview?.isHidden = true
            win.setFrame(screen.frame, display: true, animate: true)
        } else {
            win.standardWindowButton(.closeButton)?.superview?.isHidden = false
            win.titlebarAppearsTransparent = false
            win.styleMask.remove(.fullSizeContentView)
            if let f = savedFrame { win.setFrame(f, display: true, animate: true) }
            savedFrame = nil
        }
    }

    // MARK: - Stream with CRT Shader (AVPlayer → VideoOutput → Metal)

    /// A player for `url`, its picture through the CRT shader where one is chosen and runs.
    private func setupStream(url: URL, presetID: String?, size: NSSize) {
        let avPlayer = AVPlayer(url: url)
        player = avPlayer
        if presetID.map({ !attachShader(presetID: $0, size: size) }) ?? true { attachBasicView(size: size) }
        avPlayer.play()
        print("[TV] Stream \(activePresetID.map { "with CRT shader '\($0)'" } ?? "basic"): \(Self.logSafe(url))")
    }

    /// Puts the running player's picture through the shader (AVPlayerItemVideoOutput → Metal);
    /// false where Metal or the shader is not available.
    private func attachShader(presetID: String, size: NSSize) -> Bool {
        guard let item = player?.currentItem, let device = MTLCreateSystemDefaultDevice() else {
            print("[TV] No Metal device — falling back to basic player")
            return false
        }
        do {
            let r = try RetroRenderer(device: device)
            try r.loadShader(named: presetID)
            r.intensity = AppSettings.shared.defaultIntensity
            r.vignetteIntensity = AppSettings.shared.vignetteIntensity
            self.renderer = r
        } catch {
            print("[TV] Shader load failed: \(error) — falling back to basic player")
            return false
        }

        self.metalDevice = device
        self.activePresetID = presetID
        self.contentMode = .streamDirect

        CVMetalTextureCacheCreate(nil, nil, device, nil, &textureCache)

        let mv = MTKView(frame: NSRect(origin: .zero, size: size), device: device)
        mv.autoresizingMask = [.width, .height]
        mv.colorPixelFormat = .bgra8Unorm
        mv.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        mv.layer?.isOpaque = true
        mv.isPaused = false
        mv.enableSetNeedsDisplay = false
        mv.preferredFramesPerSecond = 30
        mv.delegate = self
        media = mv
        self.metalView = mv

        let outputSettings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        let videoOut = AVPlayerItemVideoOutput(pixelBufferAttributes: outputSettings)
        item.add(videoOut)
        self.videoOutput = videoOut
        return true
    }

    /// Takes the shader's Metal output off the player again (idempotent).
    private func detachShader() {
        metalView?.isPaused = true
        metalView?.delegate = nil
        if let vo = videoOutput { player?.currentItem?.remove(vo) }
        metalView = nil
        renderer = nil
        videoOutput = nil
        lastFrame = nil; preview = nil
        textureCache = nil
        metalDevice = nil
        activePresetID = nil
    }

    // MARK: - Stream Basic (AVPlayerView)

    private func attachBasicView(size: NSSize) {
        let pv = AVPlayerView(frame: NSRect(origin: .zero, size: size))
        pv.autoresizingMask = [.width, .height]
        pv.player = player
        pv.controlsStyle = .floating
        pv.showsFullScreenToggleButton = true
        media = pv
        self.playerView = pv
        self.contentMode = .streamBasic
        observePresentationSize(item: player?.currentItem)
    }

    // MARK: - URL Classification

    private static func isStreamURL(_ url: URL) -> Bool {
        let streamExtensions: Set<String> = ["m3u8", "m3u", "mp4", "mov", "ts", "mp3", "aac", "flac", "wav", "avi", "mkv"]
        if streamExtensions.contains(url.pathExtension.lowercased()) { return true }
        if let scheme = url.scheme?.lowercased(), ["rtsp", "rtmp", "mms"].contains(scheme) { return true }
        return false
    }

    /// A response the stream path plays: audio, video or an HLS playlist. A .pls playlist is
    /// audio/x-scpls but not something AVPlayer can open.
    static func isStreamMIME(_ mime: String?) -> Bool {
        guard let mime = mime?.lowercased(), mime != "audio/x-scpls" else { return false }
        return mime.hasPrefix("audio/") || mime.hasPrefix("video/")
            || ["application/vnd.apple.mpegurl", "application/x-mpegurl"].contains(mime)
    }

    // MARK: - Web Content (WKWebView)

    private func setupWebView(url: URL, size: NSSize, presetID: String?) {
        let config = WKWebViewConfiguration()
        config.allowsAirPlayForMediaPlayback = true
        let wv = WKWebView(frame: NSRect(origin: .zero, size: size), configuration: config)
        wv.autoresizingMask = [.width, .height]
        wv.navigationDelegate = self
        webStatus = "Loading…"; webFailed = false
        wv.load(URLRequest(url: url))

        let container = NSView(frame: NSRect(origin: .zero, size: size))
        container.autoresizingMask = [.width, .height]
        container.addSubview(wv)
        media = container
        setWebOverlay(presetID)

        self.webView = wv
        self.contentMode = .webContent
        print("[TV] Web content (overlay preset: \(presetID ?? "none")): \(Self.logSafe(url))")
    }

    /// Web bookmarks can't run the real Metal CRT shader (no pixel-buffer stream like
    /// AVPlayer). The lightweight scanline + vignette OVERLAY stands in for it — but
    /// only when the preset actually wants an effect (nil, "" or "none" = clean page).
    private func setWebOverlay(_ presetID: String?) {
        guard let container = media else { return }
        container.subviews.filter { $0 is CRTWebOverlay }.forEach { $0.removeFromSuperview() }
        activePresetID = nil
        guard let presetID, !presetID.isEmpty, presetID != "none" else { return }
        let overlay = CRTWebOverlay(frame: container.bounds)
        overlay.autoresizingMask = [.width, .height]
        overlay.alphaValue = CGFloat(max(0.2, min(1.0, AppSettings.shared.defaultIntensity)))
        container.addSubview(overlay)
        activePresetID = presetID
    }

    // MARK: - Aspect Ratio

    private func observePresentationSize(item: AVPlayerItem?) {
        guard let item = item else { return }
        presentationSizeObserver = item.observe(\.presentationSize, options: [.new]) { [weak self] item, _ in
            guard let self = self, !self.aspectRatioLocked else { return }
            let size = item.presentationSize
            guard size.width > 0 && size.height > 0 else { return }
            self.aspectRatioLocked = true
            let generation = self.openGeneration
            DispatchQueue.main.async { self.videoSizeReported(size, generation: generation) }
        }
    }

    /// A size report, applied only if it belongs to the stream opened now.
    func videoSizeReported(_ size: NSSize, generation: Int) {
        guard generation == openGeneration else { return }
        videoSizeKnown(size)
    }

    /// The picture's shape, once the stream reports it: the normal window keeps it; the theme
    /// player is sized round it.
    private func videoSizeKnown(_ size: NSSize) {
        videoSize = size
        guard let win = window else { return }
        win.contentAspectRatio = size
        guard savedFrame == nil else { return }
        if let skin {
            let box = skin.mediaRect.size
            let target = skin.frameSize(forMedia: fit(size, in: box))
            var f = win.frame; let top = f.maxY
            f.size = NSSize(width: max(target.width, skin.minimumSize.width), height: max(target.height, skin.minimumSize.height))
            f.origin.y = top - f.height
            win.setFrame(f, display: true)
            skin.needsLayout = true; skin.needsDisplay = true   // the film's shape is known even if the size stayed
        }
    }

    // MARK: - Cleanup

    /// Shared resource teardown — safe to call multiple times (idempotent).
    private func cleanupResources() {
        detachShader()
        drawCallCount = 0

        presentationSizeObserver?.invalidate()
        presentationSizeObserver = nil
        aspectRatioLocked = false

        scan?.timer.invalidate(); scan = nil
        player?.pause()
        player = nil; seekTarget = nil
        playerView = nil
        webView?.navigationDelegate = nil
        webView = nil
        contentMode = .streamBasic
        stateTimer?.invalidate(); stateTimer = nil
        if let o = themeObserver { NotificationCenter.default.removeObserver(o); themeObserver = nil }
        if let m = keyMonitor { NSEvent.removeMonitor(m); keyMonitor = nil }
        media = nil; skin = nil; videoSize = nil; savedFrame = nil; fullscreenHost = nil; zoomedFrom = nil
        webStatus = ""; webFailed = false
        NextMiniwindowsController.shared.removeOwn(id: Self.nextMiniID)   // a closed player leaves no tile
    }

    func close() {
        let win = window
        window = nil
        cleanupResources()
        win?.close()
        task.closed()
    }
}

// MARK: - MTKViewDelegate (Stream CRT Rendering)

extension TVBrowserWindow: MTKViewDelegate {
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        drawCallCount += 1
        guard let renderer = renderer, contentMode == .streamDirect else { return }
        // The video frame first, the drawable only then (audit 68): without a new frame only a
        // moving shader in a visible window draws the last one again; sound alone draws nothing.
        let fresh = takeNewFrame()
        guard fresh || (renderer.isAnimated && view.window?.occlusionState.contains(.visible) == true),
              let frame = lastFrame, let texture = CVMetalTextureGetTexture(frame),
              let drawable = view.currentDrawable else { return }
        renderer.render(sourceTexture: texture, to: drawable, viewportSize: view.drawableSize, opaque: true)
    }

    /// Moves the video output's newest picture into `lastFrame`; false when there is none.
    private func takeNewFrame() -> Bool {
        guard let videoOutput = videoOutput,
              let textureCache = textureCache else { return false }

        let currentTime = videoOutput.itemTime(forHostTime: CACurrentMediaTime())
        guard videoOutput.hasNewPixelBuffer(forItemTime: currentTime),
              let pixelBuffer = videoOutput.copyPixelBuffer(forItemTime: currentTime, itemTimeForDisplay: nil) else {
            return false
        }

        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)

        if !aspectRatioLocked && width > 0 && height > 0 {
            aspectRatioLocked = true
            let ratio = NSSize(width: width, height: height)
            let generation = openGeneration
            DispatchQueue.main.async { [weak self] in self?.videoSizeReported(ratio, generation: generation) }
        }

        var cvTexture: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(
            nil, textureCache, pixelBuffer, nil,
            .bgra8Unorm, width, height, 0, &cvTexture
        )
        guard status == kCVReturnSuccess, let cvTex = cvTexture else { return false }
        lastFrame = cvTex
        return true
    }
}

// MARK: - NSWindowDelegate

extension TVBrowserWindow: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        guard !reframing else { return }
        window = nil
        cleanupResources()
        task.closed()
        print("[TV] Window closed")

        if dockWasRunning {
            DockController.shared.start()
            dockWasRunning = false
        }

        // Restore global overlay if it was active before TV opened
        if let appDel = NSApp.delegate as? AppDelegate {
            appDel.restorePreviousOverlay()
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        return true
    }

    func windowDidBecomeKey(_ notification: Notification) { skin?.isFront = true }
    func windowDidResignKey(_ notification: Notification) { skin?.isFront = false }

    /// The theme player keeps the picture's shape as it is resized: the player grows round it.
    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        guard let skin, let v = videoSize, savedFrame == nil, v.width > 0 else { return frameSize }
        let chrome = NSSize(width: skin.frameSize(forMedia: .zero).width, height: skin.frameSize(forMedia: .zero).height)
        let w = max(frameSize.width, skin.minimumSize.width)
        let h = chrome.height + (w - chrome.width) * v.height / v.width
        return NSSize(width: w, height: max(h, skin.minimumSize.height))
    }

    func window(_ window: NSWindow, willUseFullScreenPresentationOptions proposedOptions: NSApplication.PresentationOptions) -> NSApplication.PresentationOptions {
        return [.autoHideMenuBar, .autoHideDock, .fullScreen]
    }

    func windowWillEnterFullScreen(_ notification: Notification) {
        print("[TV] Entering fullscreen")
        if AppSettings.shared.dockEnabled {
            dockWasRunning = true
            DockController.shared.stop()
        }
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        print("[TV] Exited fullscreen")
        if dockWasRunning {
            DockController.shared.start()
            dockWasRunning = false
        }
    }
}

/// Lightweight CRT look for web bookmarks: horizontal scanlines + edge vignette, drawn over
/// the WKWebView. Click-through (hitTest returns nil) so the page stays interactive. This is
/// NOT the full Metal shader (web content has no pixel-buffer stream) — just a tasteful overlay.
final class CRTWebOverlay: NSView {
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }   // pass all clicks through

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let b = bounds
        let intensity = max(0, min(1, CGFloat(AppSettings.shared.defaultIntensity)))
        let vig = max(0, min(1, CGFloat(AppSettings.shared.vignetteIntensity)))

        // Scanlines: a 1pt dark line every 3pt, alpha scaled by intensity.
        let lineAlpha = 0.10 + 0.18 * intensity
        NSColor.black.withAlphaComponent(lineAlpha).setFill()
        var y = b.minY
        while y < b.maxY {
            ctx.fill(CGRect(x: b.minX, y: y, width: b.width, height: 1))
            y += 3
        }

        // Vignette: radial darkening toward the corners.
        if vig > 0.01 {
            let colors = [NSColor.clear.cgColor,
                          NSColor.black.withAlphaComponent(0.55 * vig).cgColor] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                     colors: colors, locations: [0.55, 1.0]) {
                let center = CGPoint(x: b.midX, y: b.midY)
                let radius = max(b.width, b.height) * 0.72
                ctx.drawRadialGradient(grad, startCenter: center, startRadius: 0,
                                       endCenter: center, endRadius: radius,
                                       options: [.drawsAfterEndLocation])
            }
        }
    }
}

// MARK: - The theme player's controls

extension TVBrowserWindow: StreamPlayerControls {
    func togglePlay() {
        guard let p = player else { return }
        if p.timeControlStatus == .paused {
            // A live stream paused past its window goes on at the live point (Lastenheft: Direktstream).
            if let item = p.currentItem, let last = item.seekableTimeRanges.last?.timeRangeValue,
               p.currentTime() < last.start { p.seek(to: last.end) }
            p.play()
        } else { p.pause() }
        pushState()
    }
    func stop() {
        guard let p = player else { return }
        p.pause()
        if let r = p.currentItem?.seekableTimeRanges.first?.timeRangeValue, r.duration.seconds > 1 { p.seek(to: r.start) }
        pushState()
    }
    /// Dragging the track asks for a new place many times a second. Only one seek runs at a time;
    /// while it does, the newest target waits and goes next (each seek into a stream fetches and
    /// decodes from a keyframe, and a queue of exact seeks left the picture stuck and jumping).
    /// Half a second either way lands on a nearby keyframe instead of decoding up to the frame.
    func seek(to seconds: Double) {
        guard let p = player, let r = p.currentItem?.seekableTimeRanges.last?.timeRangeValue else { return }
        seekTarget = max(r.start.seconds, min(seconds, r.end.seconds))
        chaseSeek(p)
        pushState()
    }
    private func chaseSeek(_ p: AVPlayer) {
        guard !seeking, let t = seekTarget else { return }
        seeking = true
        let tolerance = CMTime(seconds: 0.5, preferredTimescale: 600)
        p.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: tolerance, toleranceAfter: tolerance) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.seeking = false
                guard self.player === p else { self.seekTarget = nil; return }
                if self.seekTarget == t { self.seekTarget = nil; self.pushState() } else { self.chaseSeek(p) }
            }
        }
    }
    /// Clicks add up: three clicks on Forward are thirty seconds, even while the first seek runs.
    func step(_ seconds: Double) {
        guard let p = player, let r = p.currentItem?.seekableTimeRanges.last?.timeRangeValue, r.duration.seconds > 1 else { return }
        seek(to: (seekTarget ?? p.currentTime().seconds) + seconds)
    }
    /// Forward plays at twice and then four times the speed where the stream allows it, else (and
    /// backwards, which most HLS streams cannot play) it seeks along in steps through the chase-seek,
    /// paused meanwhile. Live streams with nothing to seek do not wind.
    func beginScan(direction: Int) {
        endScan()
        guard let p = player, let item = p.currentItem, let r = item.seekableTimeRanges.last?.timeRangeValue, r.duration.seconds > 1 else { return }
        let d: Double = direction < 0 ? -1 : 1
        let byRate = d > 0 ? item.canPlayFastForward : item.canPlayFastReverse
        let wasPlaying = p.timeControlStatus != .paused
        if !byRate { p.pause() }
        let tick = 0.2
        let timer = Timer(timeInterval: tick, repeats: true) { [weak self] _ in
            guard let self, let s = self.scan, let p = self.player else { return }
            let rate = StreamScan.rate(scanningFor: Date().timeIntervalSince(s.since))
            if s.byRate {
                if p.rate != Float(s.direction * rate) { p.rate = Float(s.direction * rate) }
            } else {
                self.seek(to: s.at + s.direction * rate * tick)
                self.scan?.at = self.seekTarget ?? s.at   // held at the span's edge, not past it
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        scan = (d, Date(), byRate, wasPlaying, seekTarget ?? p.currentTime().seconds, timer)
        timer.fire()
    }
    func endScan() {
        guard let s = scan else { return }
        s.timer.invalidate(); scan = nil
        guard let p = player else { return }
        if s.wasPlaying { p.play() } else { p.pause() }
        pushState()
    }
    func setVolume(_ v: Float) { player?.volume = v; player?.isMuted = false; pushState() }
    func toggleMute() { player?.isMuted.toggle(); pushState() }
    func toggleFullscreen() { toggleTVFullscreen() }
    func zoomPlayer() {
        guard let win = window, savedFrame == nil, let vf = (win.screen ?? NSScreen.main)?.visibleFrame else { return }
        if let back = zoomedFrom { zoomedFrom = nil; win.setFrame(back, display: true, animate: true); return }
        // What the frame adds around the picture: bar, edges, a player's controls.
        let media = skin?.mediaRect.size ?? win.contentView?.subviews.first { $0 === self.media }?.frame.size ?? win.frame.size
        let extra = NSSize(width: win.frame.width - media.width, height: win.frame.height - media.height)
        var size: NSSize
        if let v = videoSize {   // the film at its own size, smaller only where the screen ends
            let room = NSSize(width: vf.width - extra.width, height: vf.height - extra.height)
            let film = v.width <= room.width && v.height <= room.height ? v : fit(v, in: room)
            size = skin?.frameSize(forMedia: film) ?? NSSize(width: film.width + extra.width, height: film.height + extra.height)
        } else {
            size = skin?.minimumSize ?? win.minSize   // radio: the player at its compact size
        }
        size = NSSize(width: max(size.width, win.minSize.width), height: max(size.height, win.minSize.height))
        guard size != win.frame.size else { return }
        zoomedFrom = win.frame
        let f = NSRect(x: win.frame.minX, y: win.frame.maxY - size.height, width: size.width, height: size.height)
        win.setFrame(Self.clamped(f, in: vf), display: true, animate: true)
    }
    /// A zoomed window keeps its top-left corner and stays on the visible screen.
    static func clamped(_ f: NSRect, in vf: NSRect) -> NSRect {
        var f = f
        f.size.width = min(f.width, vf.width); f.size.height = min(f.height, vf.height)
        f.origin.x = min(max(f.minX, vf.minX), vf.maxX - f.width)
        f.origin.y = min(max(f.minY, vf.minY), vf.maxY - f.height)
        return f
    }
    func closePlayer() { close() }
    /// Into its taskbar button or Dock tile while a themed desktop has one; else into the Mac's Dock.
    func minimizePlayer() { AppSettings.shared.dockEnabled ? task.minimize() : window?.miniaturize(nil) }
    func retry() { if let bm = currentBookmark { open(bookmark: bm, mode: modeOverride) } }

    func neighbourChannel(_ offset: Int) -> String? { neighbour(offset)?.name }
    func switchChannel(_ offset: Int) {
        guard let bm = neighbour(offset) else { return }
        AppSettings.shared.tvLastBookmarkURL = bm.url
        open(bookmark: bm, mode: modeOverride)
    }
    /// Only a stream that is itself on the channel list has neighbours there.
    private func neighbour(_ offset: Int) -> TVBookmark? {
        let list = AppSettings.shared.tvBookmarks
        guard let cur = currentBookmark, let i = list.firstIndex(where: { $0.url == cur.url }), list.indices.contains(i + offset) else { return nil }
        return list[i + offset]
    }
}

// MARK: - The Superbar's player card (document 78, W78.4)

/// The session as the card over its Superbar button needs it.
protocol SuperbarPlayer: AnyObject {
    var playerState: StreamPlayerState { get }
    /// "AAC · 128 kbit/s" once the stream has said so; nil before and where it does not.
    var sourceFormat: String? { get }
    /// The newest picture of the film as the player has it; nil for sound alone and without the shader.
    func previewFrame(fitting size: NSSize, scale: CGFloat) -> NSImage?
    func togglePlay()
    func stop()
    func toggleMute()
}

extension TVBrowserWindow: SuperbarPlayer {
    var isWebPage: Bool { contentMode == .webContent }

    var sourceFormat: String? {
        guard let item = player?.currentItem, item.status == .readyToPlay,
              let track = item.tracks.compactMap(\.assetTrack).first(where: { $0.mediaType == .audio }) else { return nil }
        let names: [FourCharCode: String] = [kAudioFormatMPEG4AAC: "AAC", kAudioFormatMPEG4AAC_HE: "AAC", kAudioFormatMPEG4AAC_HE_V2: "AAC",
                                             kAudioFormatMPEGLayer3: "MP3", kAudioFormatFLAC: "FLAC", kAudioFormatOpus: "Opus", kAudioFormatAppleLossless: "ALAC"]
        let codec = (track.formatDescriptions as? [CMFormatDescription])?.first.flatMap { names[CMFormatDescriptionGetMediaSubType($0)] }
        let rate = track.estimatedDataRate
        let known = [codec, rate > 1000 ? "\(Int((rate / 1000).rounded())) kbit/s" : nil].compactMap { $0 }
        return known.isEmpty ? nil : known.joined(separator: " · ")
    }

    func previewFrame(fitting size: NSSize, scale: CGFloat) -> NSImage? {
        guard let frame = lastFrame, let texture = CVMetalTextureGetTexture(frame), texture.width > 0, texture.height > 0 else { return nil }
        if let p = preview, p.frame === frame, p.size == size { return p.image }
        let k = min(size.width * scale / CGFloat(texture.width), size.height * scale / CGFloat(texture.height), 1)
        // Metal's first row is the top one, Core Image's the bottom one.
        guard let ci = CIImage(mtlTexture: texture, options: [.colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])?
            .transformed(by: CGAffineTransform(scaleX: k, y: -k)) else { return nil }
        guard let cg = Self.previewContext.createCGImage(ci, from: ci.extent) else { return nil }
        let image = NSImage(cgImage: cg, size: NSSize(width: CGFloat(cg.width) / scale, height: CGFloat(cg.height) / scale))
        preview = (frame, size, image)
        return image
    }
    private static let previewContext = CIContext(options: [.cacheIntermediates: false])
}

// MARK: - Web pages: loading and errors for the status field

extension TVBrowserWindow: WKNavigationDelegate {
    /// An address without a media extension that answers with audio or video (an Icecast radio,
    /// a bare HLS link) leaves the web view for the stream path (audit 68 P2-06).
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        guard navigationResponse.isForMainFrame, webView === self.webView,
              Self.isStreamMIME(navigationResponse.response.mimeType),
              let url = navigationResponse.response.url else { decisionHandler(.allow); return }
        decisionHandler(.cancel)
        webView.navigationDelegate = nil   // the cancel is not a load error
        let generation = openGeneration
        DispatchQueue.main.async { [weak self] in
            guard let self, self.openGeneration == generation, self.webView === webView,
                  let size = self.media?.bounds.size else { return }
            let presetID = self.activePresetID   // the web overlay's preset, nil = None
            self.webView = nil; self.webStatus = ""; self.webFailed = false; self.activePresetID = nil
            self.setupStream(url: url, presetID: presetID, size: size)
            self.reframe(force: true)
        }
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { webStatus = ""; webFailed = false; pushState() }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { webLoadFailed(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { webLoadFailed(error) }
    private func webLoadFailed(_ error: Error) {
        if (error as NSError).code == NSURLErrorCancelled { return }
        webStatus = "Cannot load: " + error.localizedDescription; webFailed = true
        pushState()
        if let win = window { installContextMenu(on: win) }   // Try Again
    }
}

extension TVBrowserWindow {
    /// What the log may say about a stream (Audit 46): scheme and host only. A private
    /// channel's address can carry a token or a password in its path or query.
    static func logSafe(_ url: URL) -> String {
        "\(url.scheme ?? "?")://\(url.host ?? "local")/…"
    }
}
