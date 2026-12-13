import AppKit
import ApplicationServices
import SkyLightBridge

/// Covers the system Apple-menu glyph (top-left of the menu bar) with the classic
/// rainbow Apple for Apple-OS themes. One borderless, **click-through** window per
/// menu-bar screen, drawn just above the menu bar. Clicks pass through
/// (`ignoresMouseEvents`) so the real Apple menu still opens underneath.
///
/// Position + size come from Accessibility: the Apple menu is the first item of an
/// app's AXMenuBar; its frame gives the exact rect to sit on. The Apple item is the
/// same for every app, so we query a real app that HAS a menu bar (Finder/whatever
/// is frontmost) and never our own LSUIElement agent — that's why a freshly-shown
/// overlay used to be misplaced until a fullscreen round-trip put a real app in front.
/// Falls back to fixed geometry (left edge + status-bar height) only if AX fails.
///
/// Shown only when: an Apple-OS theme is active, the dock is on, the menu bar is NOT
/// hidden, and not in dock-only mode.
final class RainbowAppleController {
    static let shared = RainbowAppleController()

    /// Rendered glyph height in points — sized to match the system Apple mark. Width
    /// follows the PNG aspect ratio. Tune here if it looks large/small.
    private let glyphHeightPt: CGFloat = 17
    /// Nudge the logo up by a couple of points so it sits exactly on the white glyph
    /// (the system mark is centred a touch higher than the menu-item rect's centre).
    private let glyphYOffset: CGFloat = 1.0
    private let fallbackGlyphCenterX: CGFloat = 14   // only used if AX fails

    private var windows: [NSWindow] = []
    /// The cover over the Apple on the main screen's menu bar, while it is up.
    var coverWindow: NSWindow? { windows.first { $0.isVisible && $0.screen == NSScreen.main } ?? windows.first { $0.isVisible } }
    private var observers: [NSObjectProtocol] = []
    private var imageCache: [String: NSImage] = [:]

    private init() {}

    /// Theme-independent: shown whenever a style is selected (1 = rainbow, 2 = aqua)
    /// and a menu bar is visible. Driven by `menuBarAppleStyle` (flyout cycle + Settings).
    func update() {
        let s = AppSettings.shared
        // The cover is placed by asking the menu bar (through Accessibility) where the Apple
        // is; without the permission it could only guess, and a guessed cover sits beside the
        // real Apple or half over the first menu. Better none at all — Settings says why.
        let wantShow = s.menuBarAppleStyle != 0 && !s.hideMenuBar && Self.canPlaceCover
        guard wantShow else { hide(); return }
        // Whether the cover takes the click (a theme with its own Apple menu) is settled now,
        // not after the debounce and the System Events round trip below: a cover made before
        // the theme came up ignored the mouse for seconds after the switch.
        let takes = ThemeManager.shared.activeTheme?.config.hasAppleMenu ?? false
        for win in windows {
            win.ignoresMouseEvents = !takes
            if let v = win.contentView?.subviews.first as? RainbowAppleView { v.takesClicks = takes }
        }
        // A theme switch asks several times in a row (the style's didSet, the theme-change
        // handlers, the dock's own); one answer serves them all. The check below shells out
        // to System Events, and each answer used to rebuild the windows: the logo blinked
        // once per caller.
        updateTimer?.invalidate()
        updateTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: false) { [weak self] _ in
            // A hidden/auto-hiding system menu bar means there is no Apple glyph to cover —
            // the overlay would float over a bare desktop. Checked off-main (shells out).
            DispatchQueue.global(qos: .userInitiated).async {
                let barHidden = SystemUIHelper.isMenuBarAutoHidden()
                DispatchQueue.main.async {
                    if barHidden { self?.hide() } else { self?.rebuild() }
                }
            }
        }
    }

    private var updateTimer: Timer?
    /// Runs only while a screen shows a full-screen app's Space, where the menu bar slides away.
    private var fullScreenTimer: Timer?

    /// Whether the cover can be placed at all: Accessibility grants the menu bar's geometry.
    static var canPlaceCover: Bool { AXIsProcessTrusted() }

    func hide() {
        fullScreenTimer?.invalidate(); fullScreenTimer = nil
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        observers.removeAll()
    }

    // MARK: - Build / position

    private func menuScreens() -> [NSScreen] {
        NSScreen.screensHaveSeparateSpaces ? NSScreen.screens : [NSScreen.main].compactMap { $0 }
    }

    /// The rect to overlay on a given screen: the exact AX Apple-item rect when it
    /// lands on this screen; else the AX geometry transplanted onto this screen (same
    /// left offset + width, but THIS screen's own menu-bar height — bar heights differ
    /// between the notched internal panel and external monitors); else fixed geometry.
    private func itemRect(for screen: NSScreen, axFrame: NSRect?) -> NSRect {
        if let f = axFrame, screen.frame.intersects(f) { return f.integral }   // integral → pixel-aligned
        // This screen's real menu-bar height (visibleFrame excludes it at the top).
        let ownBarH = screen.frame.maxY - screen.visibleFrame.maxY
        let menuH = ownBarH > 1 ? ownBarH : NSStatusBar.system.thickness
        if let f = axFrame,
           let src = NSScreen.screens.first(where: { $0.frame.intersects(f) }) {
            let relX = f.minX - src.frame.minX   // Apple item's offset from its screen's left edge
            return NSRect(x: screen.frame.minX + relX, y: screen.frame.maxY - menuH,
                          width: f.width, height: menuH).integral
        }
        return NSRect(x: screen.frame.minX, y: screen.frame.maxY - menuH,
                      width: fallbackGlyphCenterX * 2, height: menuH).integral
    }

    private func rebuild() {
        // Windows already up for the same screens: move them, do not blink them. Tearing them
        // down and making new ones on every screen-parameter change (a full-screen window
        // covering the menu bar is one, the boot screen and a crash are others) took the logo
        // away for a frame each time.
        let screens = menuScreens()
        if !windows.isEmpty, windows.count == screens.count {
            let img = appleImage()   // the style may have changed (rainbow → aqua)
            let takes = ThemeManager.shared.activeTheme?.config.hasAppleMenu ?? false
            for win in windows {
                win.ignoresMouseEvents = !takes
                if let v = win.contentView?.subviews.first as? RainbowAppleView { v.image = img; v.takesClicks = takes }
            }
            reposition()
            return
        }
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()

        let axFrame = Self.appleMenuFrameCocoa(primaryHeight: Self.primaryHeight)
        for screen in screens {
            windows.append(makeWindow(itemRect: itemRect(for: screen, axFrame: axFrame)))
        }
        syncFullScreen()   // a cover made on a full-screen Space starts hidden with its bar

        if observers.isEmpty {
            observers.append(NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil, queue: .main) { [weak self] _ in self?.update() })
            let ws = NSWorkspace.shared.notificationCenter
            ws.addObserver(self, selector: #selector(reposition),
                           name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
            // A real app coming to the front means the AX menu bar is now queryable —
            // re-assert position so a launch-time placement (when our agent was front)
            // self-corrects without needing a manual fullscreen round-trip.
            ws.addObserver(self, selector: #selector(reposition),
                           name: NSWorkspace.didActivateApplicationNotification, object: nil)
        }

        // Belt-and-suspenders: re-assert once shortly after show, in case AX/menu-bar
        // geometry wasn't settled yet at first build.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.reposition() }
    }

    /// Re-query AX and move the existing windows in place (no teardown).
    /// The front app is asked aside: one coming to the front answers slowly, and on the main
    /// thread that held up the genie bringing a window back (Lastenheft 58).
    private let axQueue = DispatchQueue(label: "com.retromac.rainbow-apple")
    @objc private func reposition() {
        guard !windows.isEmpty else { return }
        let primaryHeight = Self.primaryHeight
        axQueue.async { [weak self] in
            let axFrame = Self.appleMenuFrameCocoa(primaryHeight: primaryHeight)
            DispatchQueue.main.async { self?.place(axFrame) }
        }
    }

    private func place(_ axFrame: NSRect?) {
        guard !windows.isEmpty else { return }
        for win in windows {
            let screen = win.screen ?? NSScreen.main ?? NSScreen.screens.first
            guard let screen else { continue }
            let rect = itemRect(for: screen, axFrame: axFrame)
            guard win.frame != rect else { continue }
            win.setFrame(rect, display: false)
            layoutImage(in: win, itemRect: rect)
        }
        syncFullScreen()
    }

    // MARK: - Full-screen Spaces

    /// Per cover window: whether the menu bar of its full-screen Space is down right now.
    private var revealed: [ObjectIdentifier: Bool] = [:]

    /// A full-screen app hides the menu bar until the pointer reaches the top; the cover goes
    /// and comes with it there, instead of floating alone over the app. Elsewhere it stays up.
    /// The Window Server keeps its menu-bar window in place while the bar is hidden, so the
    /// bar's state is followed the way macOS drives it: the pointer at the top edge brings it
    /// down, leaving the bar lets it go, and an open menu holds it.
    private func syncFullScreen() {
        var anyFullScreen = false
        let pointer = NSEvent.mouseLocation
        for win in windows {
            guard let screen = win.screen ?? NSScreen.screens.first(where: { $0.frame.intersects(win.frame) }) else { continue }
            let id = ObjectIdentifier(win)
            let fullScreen = screen.displayUUID.map { skb_display_shows_fullscreen_space($0 as CFString) } ?? false
            anyFullScreen = anyFullScreen || fullScreen
            var show = true
            if fullScreen {
                let onScreen = pointer.x >= screen.frame.minX && pointer.x <= screen.frame.maxX
                let ownBarH = screen.frame.maxY - screen.visibleFrame.maxY
                let barH = ownBarH > 1 ? ownBarH : NSStatusBar.system.thickness
                let was = revealed[id] ?? false
                show = Self.barRevealed(was: was, pointerY: onScreen ? pointer.y : -.greatestFiniteMagnitude,
                                        screenTop: screen.frame.maxY, barHeight: barH,
                                        menuOpen: was && Self.menuIsOpen())
                revealed[id] = show
            } else {
                revealed[id] = nil
            }
            if show, !win.isVisible { win.orderFrontRegardless() }
            if !show, win.isVisible { win.orderOut(nil) }
        }
        if anyFullScreen, fullScreenTimer == nil {
            fullScreenTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.syncFullScreen() }
        } else if !anyFullScreen {
            fullScreenTimer?.invalidate(); fullScreenTimer = nil
        }
    }

    /// The menu bar of a full-screen Space: down once the pointer touches the top edge, and it
    /// stays down while the pointer is over it or one of its menus is open.
    static func barRevealed(was: Bool, pointerY: CGFloat, screenTop: CGFloat, barHeight: CGFloat, menuOpen: Bool) -> Bool {
        if pointerY >= screenTop - 1 { return true }
        return was && (pointerY >= screenTop - barHeight || menuOpen)
    }

    /// Whether a menu is open anywhere: a window at the pop-up menu level is on screen.
    private static func menuIsOpen() -> Bool {
        let level = Int(CGWindowLevelForKey(.popUpMenuWindow))
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains { $0[kCGWindowLayer as String] as? Int == level }
    }

    private func makeWindow(itemRect: NSRect) -> NSWindow {
        // A non-activating panel: the click on the cover must reach the view while another
        // app is in front (a plain window only activated RetroMac on the first click and
        // swallowed it), and it must not take the front app's focus away.
        let win = NSPanel(contentRect: itemRect, styleMask: [.borderless, .nonactivatingPanel],
                          backing: .buffered, defer: false)
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = false
        win.title = "Apple menu"   // what VoiceOver calls the window, when it is one
        // A theme with its own Apple menu (Mac OS 9 (authentic)) takes the click; every
        // other theme lets it fall through to the real Apple menu underneath.
        win.ignoresMouseEvents = !(ThemeManager.shared.activeTheme?.config.hasAppleMenu ?? false)
        win.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 1)
        win.collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary, .ignoresCycle]   // out of Mission Control with the bar
        let content = NSView(frame: NSRect(origin: .zero, size: itemRect.size))
        let iv = RainbowAppleView()
        iv.image = appleImage()
        iv.takesClicks = !win.ignoresMouseEvents
        iv.onClick = { [weak win] in
            guard let win else { return }
            AppleMenuController.shared.popUp(below: win.frame, in: win)
        }
        content.addSubview(iv)
        win.contentView = content
        layoutImage(in: win, itemRect: itemRect)
        win.orderFrontRegardless()
        return win
    }

    /// Center the rainbow Apple in the window at the fixed glyph height.
    private func layoutImage(in win: NSWindow, itemRect: NSRect) {
        guard let iv = win.contentView?.subviews.first as? RainbowAppleView else { return }
        win.contentView?.frame = NSRect(origin: .zero, size: itemRect.size)
        let img = appleImage()
        let aspect = img.size.height > 0 ? img.size.width / img.size.height : 0.86
        let h = glyphHeightPt
        let w = (h * aspect).rounded()
        iv.frame = NSRect(x: ((itemRect.width - w) / 2).rounded(),
                          y: ((itemRect.height - h) / 2 + glyphYOffset).rounded(),
                          width: w, height: h)
    }

    // MARK: - Accessibility: exact Apple-menu rect

    /// Frame of the Apple menu item in Cocoa global coords. Queries a real app that
    /// has a menu bar (never our own agent), so it's correct even right after launch.
    private static var primaryHeight: CGFloat {
        (NSScreen.screens.first { $0.frame.origin == .zero } ?? NSScreen.main)?.frame.height ?? 0
    }

    /// Any thread.
    private static func appleMenuFrameCocoa(primaryHeight: CGFloat) -> NSRect? {
        guard AXIsProcessTrusted() else { return nil }
        let own = Bundle.main.bundleIdentifier
        var apps: [NSRunningApplication] = []
        if let front = NSWorkspace.shared.frontmostApplication, front.bundleIdentifier != own {
            apps.append(front)
        }
        apps += NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.bundleIdentifier != own
        }
        for app in apps {
            if let rect = appleFrame(forPID: app.processIdentifier, primaryHeight: primaryHeight) { return rect }
        }
        return nil
    }

    private static func appleFrame(forPID pid: pid_t, primaryHeight primaryH: CGFloat) -> NSRect? {
        let axApp = AXUIElementCreateApplication(pid)
        var mbRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXMenuBarAttribute as CFString, &mbRef) == .success,
              let mb = mbRef, CFGetTypeID(mb) == AXUIElementGetTypeID() else { return nil }
        let menuBar = mb as! AXUIElement

        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(menuBar, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement], let apple = children.first else { return nil }

        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(apple, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(apple, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posVal = posRef, CFGetTypeID(posVal) == AXValueGetTypeID(),
              let sizeVal = sizeRef, CFGetTypeID(sizeVal) == AXValueGetTypeID() else { return nil }

        var pos = CGPoint.zero
        var sz = CGSize.zero
        AXValueGetValue(posVal as! AXValue, .cgPoint, &pos)
        AXValueGetValue(sizeVal as! AXValue, .cgSize, &sz)
        guard sz.width > 0, sz.height > 0 else { return nil }

        // AX: top-left origin relative to the primary display (the one at (0,0)).
        return NSRect(x: pos.x, y: primaryH - pos.y - sz.height, width: sz.width, height: sz.height)
    }

    // MARK: - Image

    /// The 1-bit Mac's solid black apple, whatever the style setting says (System 6's bar).
    func monoApple() -> NSImage {
        if let c = imageCache["mono_apple"] { return c }
        let img = drawnSolidApple(.black)
        imageCache["mono_apple"] = img
        return img
    }

    func appleImage() -> NSImage {
        // Futurama: a solid teal-green apple, drawn (no bundled PNG needed).
        if AppSettings.shared.menuBarAppleStyle == 5 {
            if let c = imageCache["futurama_apple"] { return c }
            let img = drawnSolidApple(NSColor(srgbRed: 0.13, green: 0.46, blue: 0.41, alpha: 1))
            imageCache["futurama_apple"] = img
            return img
        }
        // Halloween: the jack-o'-lantern, macOS's own emoji, trimmed to the glyph like the apples.
        if AppSettings.shared.menuBarAppleStyle == 7 {
            if let c = imageCache["pumpkin"] { return c }
            let img = Self.pumpkin()
            imageCache["pumpkin"] = img
            return img
        }
        // The 1-bit Mac's apple: solid black (System 7.1 (authentic)).
        if AppSettings.shared.menuBarAppleStyle == 6 {
            if let c = imageCache["mono_apple"] { return c }
            let img = drawnSolidApple(.black)
            imageCache["mono_apple"] = img
            return img
        }
        let name: String
        switch AppSettings.shared.menuBarAppleStyle {
        case 2: name = "aqua_apple"
        case 3: name = "aqua_classic_apple"
        case 4: name = "apple_hell"
        default: name = "rainbow_apple"
        }
        if let cached = imageCache[name] { return cached }
        let img: NSImage
        if let path = Bundle.main.path(forResource: name, ofType: "png"),
           let loaded = NSImage(contentsOfFile: path) {
            img = loaded
        } else {
            img = drawnFallbackApple()
        }
        imageCache[name] = img
        return img
    }

    /// A single-colour apple silhouette (used by the Futurama theme's teal logo). The SF Symbol
    /// carries generous internal padding, so the raw glyph sat smaller and higher than the bundled
    /// PNG apples. We render big, then TRIM to the silhouette's bounding box so the returned image
    /// is a tight apple that fills the menu-bar glyph height like the other logos.
    private func drawnSolidApple(_ color: NSColor) -> NSImage {
        let cfg = NSImage.SymbolConfiguration(pointSize: 230, weight: .black)
        guard let sym = NSImage(systemSymbolName: "apple.logo", accessibilityDescription: nil)?
            .withSymbolConfiguration(cfg) else { return NSImage() }
        // Render at the symbol's NATURAL size (its own aspect) — drawing it into a forced square
        // stretched the apple wide. Fill that rect with the tint, masked by the glyph.
        let render = sym.size
        let base = NSImage(size: render)
        base.lockFocus()
        color.setFill(); NSRect(origin: .zero, size: render).fill()
        sym.draw(in: NSRect(origin: .zero, size: render), from: .zero, operation: .destinationIn, fraction: 1.0)
        base.unlockFocus()
        guard let tiff = base.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return base }
        let W = rep.pixelsWide, H = rep.pixelsHigh
        var minX = W, minY = H, maxX = -1, maxY = -1
        for y in 0..<H { for x in 0..<W {
            if (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.05 {
                if x < minX { minX = x }; if x > maxX { maxX = x }
                if y < minY { minY = y }; if y > maxY { maxY = y }
            }
        } }
        guard maxX >= minX, maxY >= minY, let cg = rep.cgImage else { return base }
        let crop = CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
        guard let cropped = cg.cropping(to: crop) else { return base }
        return NSImage(cgImage: cropped, size: NSSize(width: crop.width, height: crop.height))
    }

    /// The system's 🎃, rendered large and cut to its outline (no artwork of our own).
    static func pumpkin() -> NSImage {
        let text = "\u{1F383}" as NSString
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 160)]
        let size = text.size(withAttributes: attrs)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        text.draw(at: .zero, withAttributes: attrs)
        NSGraphicsContext.restoreGraphicsState()
        var minX = rep.pixelsWide, minY = rep.pixelsHigh, maxX = -1, maxY = -1
        for y in 0..<rep.pixelsHigh { for x in 0..<rep.pixelsWide where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.05 {
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        } }
        guard maxX >= minX, let cg = rep.cgImage?.cropping(to: CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1))
        else { return NSImage(size: size) }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    /// Fallback only if the bundled PNG is missing: six-stripe rainbow from the
    /// `apple.logo` SF Symbol silhouette.
    private func drawnFallbackApple() -> NSImage {
        let size = NSSize(width: 200, height: 238)
        let stripes: [NSColor] = [
            NSColor(srgbRed: 0.380, green: 0.733, blue: 0.275, alpha: 1),
            NSColor(srgbRed: 0.992, green: 0.722, blue: 0.153, alpha: 1),
            NSColor(srgbRed: 0.961, green: 0.510, blue: 0.122, alpha: 1),
            NSColor(srgbRed: 0.878, green: 0.227, blue: 0.243, alpha: 1),
            NSColor(srgbRed: 0.588, green: 0.239, blue: 0.592, alpha: 1),
            NSColor(srgbRed: 0.000, green: 0.616, blue: 0.863, alpha: 1),
        ]
        let img = NSImage(size: size)
        img.lockFocus()
        let rect = NSRect(origin: .zero, size: size)
        let stripeH = size.height / CGFloat(stripes.count)
        for (i, c) in stripes.enumerated() {
            c.setFill()
            NSRect(x: 0, y: size.height - CGFloat(i + 1) * stripeH,
                   width: size.width, height: stripeH).fill()
        }
        let cfg = NSImage.SymbolConfiguration(pointSize: 220, weight: .black)
        if let sym = NSImage(systemSymbolName: "apple.logo", accessibilityDescription: nil)?
            .withSymbolConfiguration(cfg) {
            sym.draw(in: rect, from: .zero, operation: .destinationIn, fraction: 1.0)
        }
        img.unlockFocus()
        return img
    }
}

/// Draws the rainbow Apple with high-quality interpolation at the view's exact
/// backing-pixel size, so the down-scale to ~16pt stays crisp instead of the soft
/// result NSImageView's default minification produced.
private final class RainbowAppleView: NSView {
    var image: NSImage? { didSet { needsDisplay = true } }
    /// With a theme's own Apple menu it is a button VoiceOver can press; otherwise only a
    /// picture over the real Apple, and its window no window at all — VoiceOver read it as an
    /// empty system dialogue and landed in it after an app was picked from a menu.
    var takesClicks = false { didSet { window?.setAccessibilityElement(takesClicks) } }
    var onClick: (() -> Void)?
    override func viewDidMoveToWindow() { window?.setAccessibilityElement(takesClicks) }
    override func isAccessibilityElement() -> Bool { takesClicks }
    override func accessibilityRole() -> NSAccessibility.Role? { .menuButton }
    override func accessibilityLabel() -> String? { "Apple menu" }
    override func accessibilityPerformPress() -> Bool { onClick?(); return takesClicks }
    override func hitTest(_ point: NSPoint) -> NSView? { takesClicks ? super.hitTest(point) : nil }   // only a theme's own Apple menu intercepts
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { takesClicks }   // the first click counts, whoever is in front
    override func mouseDown(with event: NSEvent) { if takesClicks { onClick?() } }
    override func draw(_ dirtyRect: NSRect) {
        guard let image else { return }
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1.0)
    }
}
