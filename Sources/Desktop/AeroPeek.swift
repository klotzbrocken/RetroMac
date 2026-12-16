import AppKit
import ScreenCaptureKit

/// Windows 7's Aero Peek: one temporary view for the Show Desktop strip (the desktop), Alt+Tab and
/// the Superbar's window cards (one window where it really is), the other windows as glass
/// outlines (Lastenheft 41.4, 64a, document 78). macOS lets no app make another app's windows
/// transparent, so pictures lie over them instead: nothing is activated, moved or minimised.
/// One owner at a time; whoever comes next takes the old one's view down first.
final class AeroPeek {
    static let shared = AeroPeek()
    enum Owner { case strip, switcher, card }
    enum Target: Equatable { case desktop, window(CGWindowID) }
    /// What one display shows, in its own coordinates.
    struct Scene {
        let screen: NSScreen
        var ground: NSImage?
        var outlines: [NSRect] = []
        /// The chosen window's part on this display, as large as the display and clear around it.
        var still: NSImage?
        /// No picture of the desktop with its icons could be taken: the real icons come up.
        var raisesIcons = false
    }

    /// Who is waiting or showing.
    private(set) var owner: Owner?
    private(set) var target: Target?
    private var panels: [NSPanel] = []
    private var pending: DispatchWorkItem?
    private var generation = 0
    private var raised = false
    private static let escapeKey = "aeroPeek"
    /// Makes the pictures, none where the target cannot be shown. Tests put their own here.
    var scenes: (Target) async -> [Scene] = { await AeroPeek.live($0) }

    var isVisible: Bool { !panels.isEmpty }
    var isOn: Bool { ThemeManager.shared.activeTheme?.config.id == AeroSnap.themeID && AppSettings.shared.win7Peek }

    private init() {
        let gone: (Notification) -> Void = { _ in AeroPeek.shared.end() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main, using: gone)
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main, using: gone)
    }

    /// Half a second on `target` shows it; whatever was there goes at once. `onEscape` is what
    /// Escape does while the view is up, nil where the owner has that key already.
    func rest(on target: Target, owner: Owner, onEscape: (() -> Void)? = nil) {
        end()
        guard isOn else { return }
        self.owner = owner
        self.target = target
        let gen = generation
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, gen == self.generation else { return }
                let scenes = await self.scenes(target)
                guard gen == self.generation, self.isOn, !scenes.isEmpty else { return }
                self.present(scenes, onEscape: onEscape)
            }
        }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: item)
    }

    /// Only the waiting: what already shows stays.
    func stopWaiting(_ who: Owner) { if who == owner, !isVisible { end() } }

    /// Takes the view down and lets late pictures go; with `who`, only that owner's.
    func end(_ who: Owner? = nil) {
        guard who == nil || who == owner else { return }
        generation += 1
        pending?.cancel(); pending = nil
        owner = nil; target = nil
        HeldKeys.release(Self.escapeKey)
        panels.forEach { $0.orderOut(nil) }
        panels = []
        if raised { DesktopIconsController.shared.raiseForPeek(false); raised = false }
    }

    /// The strip at the right end of the taskbar.
    func hover(_ inside: Bool) {
        guard inside else { return end(.strip) }
        rest(on: .desktop, owner: .strip, onEscape: { [weak self] in self?.end() })
    }

    func click() {
        end()
        DockView.toggleShowDesktop()
    }

    private func present(_ scenes: [Scene], onEscape: (() -> Void)?) {
        for s in scenes {
            let p = NSPanel(contentRect: s.screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.level = NSWindow.Level(rawValue: DockWindow.defaultLevel - 1)   // over the windows, under the taskbar and its cards
            p.isOpaque = true
            p.hasShadow = false
            p.ignoresMouseEvents = true
            p.hidesOnDeactivate = false
            p.isReleasedWhenClosed = false
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
            p.contentView = PeekView(scene: s)
            p.alphaValue = 0
            p.orderFrontRegardless()
            #if DEBUG
            if NSClassFromString("XCTestCase") != nil { panels.append(p); continue }   // tests leave the user's screen alone
            #endif
            p.animator().alphaValue = 1
            panels.append(p)
        }
        if scenes.contains(where: \.raisesIcons) { DesktopIconsController.shared.raiseForPeek(true); raised = true }
        if let onEscape { HeldKeys.hold(Self.escapeKey, keys: [.escape]) { _ in onEscape() } }
    }

    // MARK: - The real windows

    /// The windows a person sees as windows, front to back, in Cocoa's coordinates: every
    /// program's and RetroMac's own, without its title bars, its gadgets and, by their level, its
    /// taskbar, menus and previews.
    private static func windows() -> [(id: CGWindowID, frame: NSRect)] {
        let primary = NSScreen.screens.first?.frame.maxY ?? 0, gadgets = gadgets
        return (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { info in
            guard (info[kCGWindowLayer as String] as? Int) == 0, let id = info[kCGWindowNumber as String] as? CGWindowID,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let b = info[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: b), r.width > 40, r.height > 40 else { return nil }
            if (info[kCGWindowOwnerPID as String] as? pid_t) == getpid() {
                guard let w = NSApp.window(withWindowNumber: Int(id)), !RetroMacApplication.isDecorative(w), !gadgets.contains(id) else { return nil }
            }
            return (id, NSRect(x: r.minX, y: primary - r.maxY, width: r.width, height: r.height))
        }
    }

    /// The clock and the processor meter: they belong to the desktop, not to the windows.
    static var gadgets: Set<CGWindowID> {
        Set([ClockWidgetController.shared.windowNumber, CPUMonitorController.shared.windowNumber].compactMap { $0 }.filter { $0 > 0 }.map { CGWindowID($0) })
    }

    /// Each display's own desktop and, for a window, its part there as the window server draws it
    /// alone, with RetroMac's title bar on it. Without a picture of the window there is no view at
    /// all: an empty one would only hide the screen.
    @MainActor private static func live(_ target: Target) async -> [Scene] {
        let list = windows(), permitted = CGPreflightScreenCaptureAccess()
        var chosen: (id: CGWindowID, frame: NSRect)?
        if case .window(let id) = target {
            guard permitted, let w = list.first(where: { $0.id == id }) else { return [] }
            chosen = w
        }
        let content = chosen == nil ? nil : try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        var out: [Scene] = []
        for screen in NSScreen.screens {
            var s = Scene(screen: screen)
            func local(_ r: NSRect) -> NSRect { r.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY) }
            s.outlines = list.filter { $0.id != chosen?.id && $0.frame.intersects(screen.frame) }.reversed().map { local($0.frame) }
            if let chosen, chosen.frame.intersects(screen.frame) {
                let parts = TitleBarOverlayController.shared.windowNumbers(over: chosen.id).union([chosen.id])
                guard let content, let img = await picture(of: content.windows.filter { parts.contains($0.windowID) }, on: screen, in: content) else { return [] }
                s.still = NSImage(cgImage: img, size: screen.frame.size)
            }
            if permitted, let g = await Flip3D.ground(screen) {
                s.ground = NSImage(cgImage: g, size: screen.frame.size)
            } else {
                s.ground = NSWorkspace.shared.desktopImageURL(for: screen).flatMap(NSImage.init(contentsOf:))
                s.raisesIcons = true
            }
            out.append(s)
        }
        return out
    }

    private static func picture(of windows: [SCWindow], on screen: NSScreen, in content: SCShareableContent) async -> CGImage? {
        guard !windows.isEmpty, let display = content.displays.first(where: { $0.displayID == screen.displayID }) else { return nil }
        let c = SCStreamConfiguration()
        c.width = Int(screen.frame.width * screen.backingScaleFactor); c.height = Int(screen.frame.height * screen.backingScaleFactor)
        c.showsCursor = false
        c.backgroundColor = .clear; c.pixelFormat = kCVPixelFormatType_32BGRA   // clear around the window
        return try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: display, including: windows), configuration: c)
    }

    final class PeekView: NSView {
        private let scene: Scene
        init(scene: Scene) { self.scene = scene; super.init(frame: NSRect(origin: .zero, size: scene.screen.frame.size)) }
        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func draw(_ dirtyRect: NSRect) {
            NSColor.black.setFill()
            bounds.fill()
            if let img = scene.ground, img.size.width > 0, img.size.height > 0 {
                let s = max(bounds.width / img.size.width, bounds.height / img.size.height)
                let size = NSSize(width: img.size.width * s, height: img.size.height * s)
                img.draw(in: NSRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2, width: size.width, height: size.height))
            }
            for r in scene.outlines where r.intersects(bounds) {
                let outer = NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6)
                NSColor(white: 1, alpha: 0.10).setFill()
                outer.fill()
                NSColor(white: 0, alpha: 0.45).setStroke()
                outer.lineWidth = 1
                outer.stroke()
                let inner = NSBezierPath(roundedRect: r.insetBy(dx: 1.5, dy: 1.5), xRadius: 5, yRadius: 5)
                NSColor(white: 1, alpha: 0.55).setStroke()
                inner.lineWidth = 1
                inner.stroke()
            }
            scene.still?.draw(in: bounds)
        }
    }
}
