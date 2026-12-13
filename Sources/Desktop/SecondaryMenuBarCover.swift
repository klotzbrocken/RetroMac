import AppKit
import SkyLightBridge

/// Under System 6 to 9 and Rhapsody a second display had no menu bar: the desktop ran to its top.
/// Those themes turn Reduce Transparency on, so macOS's bar there is solid and modern, and the
/// strip painted into the wallpaper never showed through it (found beside CopyCat). Each other
/// display's bar is covered with the top of its own wallpaper instead, click-through, and the Mac's
/// bar comes through while the pointer is at that display's top or one of its menus is open.
final class SecondaryMenuBarCover {
    static let shared = SecondaryMenuBarCover()
    private var covers: [CGDirectDisplayID: (panel: NSPanel, down: Bool)] = [:]
    private var poll: Timer?
    private var observer: NSObjectProtocol?

    /// Whether `config` wants the covers: its "Classic Finder" tweaks turn Reduce Transparency on.
    static func wanted(_ config: DockThemeConfig, isBuiltIn: Bool) -> Bool {
        AppSettings.shared.themeApplySystemTweaks && isBuiltIn
            && (config.systemTweaks ?? []).contains { $0.key == "reduceTransparency" && $0.value == "true" }
    }

    func sync() {
        guard let theme = ThemeManager.shared.activeTheme, Self.wanted(theme.config, isBuiltIn: theme.isBuiltIn),
              !AppSettings.shared.hideMenuBar else { return hide() }
        let primary = NSScreen.primaryDisplay ?? NSScreen.screens.first
        var kept: [CGDirectDisplayID: (panel: NSPanel, down: Bool)] = [:]
        for screen in NSScreen.screens where screen != primary {
            let h = ThemeManager.shared.menuBarHeight(of: screen)
            let id = screen.displayID
            guard h > 0, let url = ThemeManager.shared.shownWallpaper(on: screen),
                  let band = Self.topBand(of: url, screen: screen.frame.size, height: h) else { continue }
            let frame = NSRect(x: screen.frame.minX, y: screen.frame.maxY - h, width: screen.frame.width, height: h)
            let panel = covers.removeValue(forKey: id)?.panel ?? Self.makePanel()
            panel.setFrame(frame, display: false)
            (panel.contentView as? NSImageView)?.image = NSImage(cgImage: band, size: frame.size)
            panel.orderFrontRegardless()
            kept[id] = (panel, false)
        }
        covers.values.forEach { $0.panel.orderOut(nil) }
        covers = kept
        guard !covers.isEmpty else { return hide() }
        if poll == nil {
            let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.follow() }
            RunLoop.main.add(t, forMode: .common)
            poll = t
        }
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                              object: nil, queue: .main) { [weak self] _ in self?.sync() }
        }
    }

    func hide() {
        covers.values.forEach { $0.panel.orderOut(nil) }
        covers = [:]
        poll?.invalidate(); poll = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
    }

    /// The Mac's bar comes through as macOS brings it: the pointer at the top, held by an open menu;
    /// and a full-screen Space keeps its own way.
    private func follow() {
        let p = NSEvent.mouseLocation
        for (id, cover) in covers {
            guard let screen = NSScreen.screens.first(where: { $0.displayID == id }) else { continue }
            let full = screen.displayUUID.map { skb_display_shows_fullscreen_space($0 as CFString) } ?? false
            let inside = p.x >= screen.frame.minX && p.x <= screen.frame.maxX
            let down = full || RainbowAppleController.barRevealed(
                was: cover.down, pointerY: inside ? p.y : -.greatestFiniteMagnitude, screenTop: screen.frame.maxY,
                barHeight: cover.panel.frame.height, menuOpen: cover.down && Self.menuOpen())
            guard down != cover.down else { continue }
            covers[id]?.down = down
            if down { cover.panel.orderOut(nil) } else { cover.panel.orderFrontRegardless() }
        }
    }

    private static func menuOpen() -> Bool {
        let level = Int(CGWindowLevelForKey(.popUpMenuWindow))
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains { $0[kCGWindowLayer as String] as? Int == level }
    }

    private static func makePanel() -> NSPanel {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)   // over the Mac's bar, under its menus
        p.isOpaque = true; p.hasShadow = false; p.hidesOnDeactivate = false
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]   // out of Mission Control, as the bar it covers
        let view = NSImageView()
        view.imageScaling = .scaleAxesIndependently
        p.contentView = view
        return p
    }

    /// The top `height` points of `url` laid on a `screen`-sized desktop the way macOS fills it
    /// (scaled to cover, centred).
    static func topBand(of url: URL, screen: CGSize, height: CGFloat) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              screen.width > 0, screen.height > 0 else { return nil }
        let iw = CGFloat(image.width), ih = CGFloat(image.height)
        let s = max(screen.width / iw, screen.height / ih)
        return image.cropping(to: CGRect(x: (iw * s - screen.width) / 2 / s, y: (ih * s - screen.height) / 2 / s,
                                         width: screen.width / s, height: max(1, height / s)).integral)
    }
}
