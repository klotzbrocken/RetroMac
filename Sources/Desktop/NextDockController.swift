import AppKit

/// The NeXTSTEP Dock: a fixed, CURATED column of tiles pinned to the right screen edge — the
/// authentic NeXT look (Workspace mark, a live clock/calendar tile, a few app tiles, and the
/// Recycler pinned at the very bottom). Unlike RetroMac's normal DockView this is NOT a launcher
/// for the user's running apps (the NeXT theme sets `hidesDock`, so DockView is suppressed); it is
/// its own desktop-level panel, mirroring `NextMenuController`. Tiles are drawn with `NeXTChrome`
/// so the dock matches the menu and window chrome pixel-for-pixel.
/// NeXTSTEP 3.3's window order, front to back: menus being tracked, attention panels, the main
/// menu, docked apps, ordinary windows; loose app icons and miniwindows get no place in front, so
/// any window covers them (Änderung 44). Roles, not NeXT's numbers.
enum NextTier {
    /// Loose app icons, miniwindows and a lowered Dock: over the desktop icons, under every window.
    static let icons = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 1)
    static let dock = NSWindow.Level(rawValue: 5)
    static let mainMenu = NSWindow.Level(rawValue: 6)
    /// A submenu while it is open from the main menu.
    static let trackedMenu = NSWindow.Level(rawValue: 7)
}

final class NextDockController {

    static let shared = NextDockController()
    private var window: NSPanel?
    /// Where the dock column is on screen, while it is up.
    var visibleFrame: NSRect? { window?.isVisible == true ? window?.frame : nil }
    private var view: NextDockView?
    private init() {}

    /// Alternate-click on the cube lets windows cover the Dock; the same click on it again brings
    /// it back in front. Kept here so a dock rebuild keeps it.
    private(set) var lowered = false
    func toggleLowered() {
        lowered.toggle()
        window?.level = lowered ? NextTier.icons : NextTier.dock
    }

    func update() {
        guard let theme = ThemeManager.shared.activeTheme, theme.config.isNextStep else { hide(); return }
        show(theme: theme)
    }

    func hide() {
        NextAppsWindowController.shared.close()
        view?.stop()
        window?.orderOut(nil)
        window = nil
        view = nil
    }

    private func show(theme: ThemeBundle) {
        let firstShow = (window == nil)
        if window == nil {
            let panel = TopEdgePanel(contentRect: NSRect(x: 0, y: 0, width: NextDockView.width, height: 400),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.level = lowered ? NextTier.icons : NextTier.dock
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.title = "Dock"   // what VoiceOver calls it; nothing shows it
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            panel.hidesOnDeactivate = false
            window = panel
        }
        view?.stop()   // the old view's clock timer would keep running in the run loop
        let v = NextDockView(theme: theme)
        window?.contentView = v
        view = v
        reposition()
        window?.orderFront(nil)
        v.start()
        // On NeXTSTEP the Workspace File Viewer was always present — it opened at login and stayed
        // up. Mirror that: when the theme first activates, bring up the File Viewer once (the user
        // can still close it). Only on first show, so a later theme refresh doesn't steal focus.
        if firstShow { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { NextAppsWindowController.shared.show() } }
    }

    private func reposition() {
        guard let window = window, let screen = NSScreen.main else { return }
        let f = NextDockView.workspace(of: screen)
        // Full-height strip flush to the right edge.
        window.setFrame(NSRect(x: f.maxX - NextDockView.width, y: f.minY, width: NextDockView.width, height: f.height), display: true)
        view?.frame = NSRect(x: 0, y: 0, width: NextDockView.width, height: f.height)
        FloatingLauncherButton.shared.dockChanged()
        view?.needsDisplay = true
    }
}

// MARK: - View

final class NextDockView: NSView {
    static let width: CGFloat = 68

    /// The screen NeXT's dock and Workspace menu stand in: up to the very top while RetroMac hides
    /// the Mac menu bar. Under a notch `visibleFrame` keeps the bar's 37 pt even when it is hidden.
    static func workspace(of screen: NSScreen) -> NSRect {
        var f = screen.visibleFrame
        if AppSettings.shared.hideMenuBar { f.size.height = screen.frame.maxY - f.minY }
        return f
    }
    private let tile: CGFloat = 64
    private let clockH: CGFloat = 96

    private let theme: ThemeBundle
    private var clockTimer: Timer?
    private var lastMinute = -1
    private var workspaceObservers: [NSObjectProtocol] = []
    private var librarianObserver: NSObjectProtocol?
    private var trashObserver: NSObjectProtocol?
    private var trashFull = false
    /// The tile a single click chose; a double-click runs it (NeXT's dock).
    private var selected: Int?
    private static let recyclerIndex = -1

    /// A curated tile. Every cell is painted on the silver NeXT dock tile; the icon art is then
    /// composited on top (edge-to-edge for shipped NeXT art, inset for custom images).
    /// `isClock` draws the live clock/calendar instead of an icon.
    private struct Tile {
        let label: String          // what VoiceOver calls it
        let icon: String?          // theme icon file; nil = clock tile
        var isClock: Bool = false
        var bundleID: String? = nil   // a docked app: its "…" shows while it isn't running
        var isOpen: (() -> Bool)? = nil   // a RetroMac window docked as an app: the "…" while it is closed
        let action: (() -> Void)?
        var rect: NSRect = .zero
    }
    private var tiles: [Tile] = []

    init(theme: ThemeBundle) {
        self.theme = theme
        super.init(frame: NSRect(x: 0, y: 0, width: NextDockView.width, height: 400))
        wantsLayer = true
        buildTiles()
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { false }   // y-up; recycler pinned to the bottom

    /// The apps the dock holds, which get no loose app icon of their own while they run.
    static let dockedApps = ["com.apple.mail"]

    static func isRunning(_ bundleID: String) -> Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == bundleID }
    }

    private static func openApp(_ bundleID: String) {
        NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == bundleID }?.unhide()
        AppLauncher.launchOrActivate(bundleID: bundleID)
    }

    private func openHome() { NextAppsWindowController.shared.show(folder: URL(fileURLWithPath: NSHomeDirectory())) }
    private func openTrash() { NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory() + "/.Trash")) }

    private func buildTiles() {
        // Curated NeXT column (top→down). The nx_* icons are the authentic "Fleet" tiles that
        // already carry the grey bevel, so they are composited edge-to-edge on the silver cell.
        tiles = [
            Tile(label: "Workspace", icon: "nx_workspace.png", action: { NextAppsWindowController.shared.toggle() }),   // NeXT cube → File Viewer
            Tile(label: "Clock", icon: nil, isClock: true, action: { ClockWidgetController.shared.show() }),  // Clock widget
            Tile(label: "Processor Monitor", icon: "nx_media.png", action: { CPUMonitorController.shared.show() }),             // Processor Monitor widget
            Tile(label: "Notepad", icon: "nx_edit.png", action: { NotepadController.shared.show() }),                 // Notepad widget
            Tile(label: "Home", icon: "nx_home.png", action: { [weak self] in self?.openHome() }),
            Tile(label: "Mail", icon: "nx_mail.png", bundleID: "com.apple.mail", action: { Self.openApp("com.apple.mail") }),
            // Librarian searched the machine's files by their words: RetroMac's file search over Spotlight (Lastenheft 44).
            Tile(label: "Librarian", icon: "nx_librarian.png", isOpen: { NextLibrarianController.shared.isOpen }, action: { NextLibrarianController.shared.show() }),
        ]
    }

    func start() {
        stop()
        // Checked every 10 s, drawn only when the minute (and with it the date) changed.
        let t = Timer(timeInterval: 10, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        clockTimer = t
        // The "…" of a docked app follows its launch and quit.
        let nc = NSWorkspace.shared.notificationCenter
        workspaceObservers = [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification].map {
            nc.addObserver(forName: $0, object: nil, queue: .main) { [weak self] _ in self?.needsDisplay = true }
        }
        librarianObserver = NotificationCenter.default.addObserver(forName: NextLibrarianController.changed, object: nil, queue: .main) { [weak self] _ in self?.needsDisplay = true }
        trashObserver = DistributedNotificationCenter.default().addObserver(forName: NSNotification.Name("com.apple.finder.trashdirectory.changed"),
                                                                           object: nil, queue: .main) { [weak self] _ in
            TrashState.invalidate(); self?.readTrash()
        }
        readTrash()
    }
    func stop() {
        clockTimer?.invalidate(); clockTimer = nil
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        workspaceObservers = []
        if let o = librarianObserver { NotificationCenter.default.removeObserver(o); librarianObserver = nil }
        if let trashObserver { DistributedNotificationCenter.default().removeObserver(trashObserver) }
        trashObserver = nil
    }
    private func tick() {
        let m = Calendar.current.component(.minute, from: Date())
        if m != lastMinute { lastMinute = m; needsDisplay = true }
        readTrash()   // TrashState answers from its cache for 10 s
    }
    private func readTrash() {
        TrashState.isEmpty { [weak self] empty in
            guard let self, self.trashFull == empty else { return }
            self.trashFull = !empty; self.needsDisplay = true
        }
    }

    // MARK: Layout

    /// Assign rects: main tiles stacked from the TOP, recycler pinned to the BOTTOM.
    private func layoutTiles() {
        var y = bounds.maxY - 4
        for i in tiles.indices {
            let h = tiles[i].isClock ? clockH : tile
            y -= h
            tiles[i].rect = NSRect(x: (bounds.width - tile) / 2, y: y, width: tile, height: h)
            y -= 2   // thin desktop gap between tiles
        }
    }

    // MARK: Draw

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        layoutTiles()
        lastMinute = Calendar.current.component(.minute, from: Date())
        for (i, t) in tiles.enumerated() {
            drawTile(t, in: ctx)
            if selected == i { drawSelection(t.rect, in: ctx) }
        }
        drawRecycler(in: ctx)
        if selected == Self.recyclerIndex { drawSelection(recyclerRect, in: ctx) }
    }

    private func drawSelection(_ r: NSRect, in ctx: CGContext) {
        NeXTChrome.black.withAlphaComponent(0.22).setFill(); ctx.fill(r.insetBy(dx: 2, dy: 2))
    }

    private func drawTile(_ t: Tile, in ctx: CGContext) {
        // Every dock cell ALWAYS gets the silver NeXT tile as its background (as in the original).
        NeXTChrome.dockTile(t.rect, flipped: false, in: ctx)
        if t.isClock { drawClock(in: t.rect, ctx: ctx); return }
        guard let name = t.icon else { return }   // silver tile only
        // A user "Change Icon…" override (per tile icon name) wins over the shipped art.
        let overridePath = Self.iconOverride(name)
        let img = overridePath.flatMap { NSImage(contentsOfFile: $0) }
            ?? theme.iconResource(name).flatMap { NSImage(contentsOf: $0) }
        guard let img else { return }
        // Curated bundled nx_* art is a full silver tile (edge-to-edge). A "Change Icon…" pick
        // fills the whole cell when "Ganze Fläche füllen" was set (full-tile Fleet art), else it
        // sits inset on the silver tile (a motif or custom photo).
        let fillWhole = overridePath == nil || Self.iconFill(name)
        NextDockView.composite(img, on: t.rect, fillWhole: fillWhole, in: ctx)
        if let bid = t.bundleID, !Self.isRunning(bid) { drawDots(in: t.rect, ctx: ctx) }
        if let isOpen = t.isOpen, !isOpen() { drawDots(in: t.rect, ctx: ctx) }
    }

    /// Composite an icon onto a dock cell whose silver tile is already painted. `fillWhole` draws
    /// it edge-to-edge (the art carries its own tile); otherwise it sits inset so the silver tile
    /// shows around it.
    static func composite(_ img: NSImage, on rect: NSRect, fillWhole: Bool, in ctx: CGContext) {
        let target = fillWhole ? rect : rect.insetBy(dx: 9, dy: 9)
        img.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1,
                 respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
    }

    /// The NeXT "…" mark (three LIGHT dots, along the very bottom-left) shown on a docked app that
    /// isn't running. Sits low, clear of the icon art, in a light grey (as in the original).
    private func drawDots(in r: NSRect, ctx: CGContext) {
        NSColor(srgbRed: 0.87, green: 0.87, blue: 0.92, alpha: 1).setFill()
        let d: CGFloat = 3, gap: CGFloat = 5
        let y = r.minY + 3
        for i in 0..<3 {
            ctx.fillEllipse(in: NSRect(x: r.minX + 6 + CGFloat(i) * gap, y: y, width: d, height: d))
        }
    }

    /// Bottom-pinned Recycler tile. Uses the authentic full-tile NeXT recycler art (grey bevel
    /// already baked in), drawn edge-to-edge like the other dock tiles.
    private func drawRecycler(in ctx: CGContext) {
        let r = recyclerRect
        NeXTChrome.dockTile(r, flipped: false, in: ctx)   // silver base, like every dock cell
        if let img = theme.iconResource("nx_recycler.png").flatMap({ NSImage(contentsOf: $0) }) {
            img.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
                     hints: [.interpolation: NSImageInterpolation.high.rawValue])
        }
        if trashFull { Self.drawBall(in: r, ctx: ctx) }
    }

    /// The black ball in the middle of the arrows: NeXT's sign that the Recycler holds something
    /// (User's Guide p. 92). Drawn, as the shipped art has only the empty state.
    static func drawBall(in r: NSRect, ctx: CGContext) {
        let d = r.width * 0.30
        let ball = NSRect(x: r.midX - d / 2, y: r.midY - d / 2, width: d, height: d)
        let shade = NSGradient(colors: [NSColor(white: 0.55, alpha: 1), NSColor(white: 0.12, alpha: 1), .black])
        shade?.draw(in: NSBezierPath(ovalIn: ball), relativeCenterPosition: NSPoint(x: -0.35, y: 0.4))
    }

    /// The iconic NeXT clock/calendar tile: green digital time on a dark LCD, a white calendar
    /// leaf below with weekday, big day number and month. Drawn natively (no logo/trademark).
    private func drawClock(in r: NSRect, ctx: CGContext) {
        let now = Date()
        let cal = Calendar.current
        let comps = cal.dateComponents([.hour, .minute, .weekday, .day, .month], from: now)
        let hour24 = comps.hour ?? 0
        let minute = comps.minute ?? 0
        let pm = hour24 >= 12
        var h12 = hour24 % 12; if h12 == 0 { h12 = 12 }
        let timeStr = String(format: "%d:%02d", h12, minute)
        let weekday = cal.shortWeekdaySymbols[(comps.weekday ?? 1) - 1].uppercased()
        let day = comps.day ?? 1
        let month = cal.shortMonthSymbols[(comps.month ?? 1) - 1].uppercased()

        // LCD panel (top ~38%) — black with green digits.
        let lcd = NSRect(x: r.minX + 4, y: r.maxY - 34, width: r.width - 8, height: 26)
        NeXTChrome.black.setFill(); ctx.fill(lcd)
        NeXTChrome.bevel(lcd, raised: false, flipped: false, in: ctx)
        let green = NSColor(srgbRed: 0.20, green: 0.95, blue: 0.35, alpha: 1)
        // NeXT rendered its clock in Helvetica (its main UI font), not a monospace/LCD face.
        let tFont = NeXTChrome.titleFont(16)
        drawStr(timeStr, in: lcd.insetBy(dx: 4, dy: 3), font: tFont, color: green, align: .left)
        drawStr(pm ? "PM" : "AM", in: lcd.insetBy(dx: 4, dy: 6), font: NeXTChrome.titleFont(9), color: green, align: .right)

        // Calendar leaf (below) — white with black text.
        let leaf = NSRect(x: r.minX + 10, y: r.minY + 6, width: r.width - 20, height: r.height - 44)
        NSColor.white.setFill(); ctx.fill(leaf)
        NeXTChrome.bevel(leaf, raised: true, flipped: false, in: ctx)
        drawStr(weekday, in: NSRect(x: leaf.minX, y: leaf.maxY - 14, width: leaf.width, height: 12),
                font: NeXTChrome.titleFont(9), color: .black, align: .center)
        drawStr("\(day)", in: NSRect(x: leaf.minX, y: leaf.minY + 12, width: leaf.width, height: leaf.height - 26),
                font: NeXTChrome.titleFont(22), color: .black, align: .center)
        drawStr(month, in: NSRect(x: leaf.minX, y: leaf.minY + 1, width: leaf.width, height: 12),
                font: NeXTChrome.titleFont(9), color: .black, align: .center)
    }

    private func drawStr(_ s: String, in r: NSRect, font: NSFont, color: NSColor, align: NSTextAlignment) {
        let p = NSMutableParagraphStyle(); p.alignment = align
        let a: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: p]
        let h = (s as NSString).size(withAttributes: a).height
        (s as NSString).draw(in: NSRect(x: r.minX, y: r.midY - h/2, width: r.width, height: h), withAttributes: a)
    }

    // MARK: Clicks

    private var recyclerRect: NSRect { NSRect(x: (bounds.width - tile) / 2, y: bounds.minY + 4, width: tile, height: tile) }

    /// One click selects a tile, a double-click runs it, as on NeXT; an Alternate-click on the
    /// cube lowers the Dock under the windows or brings it back.
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        layoutTiles()
        let hit = recyclerRect.contains(p) ? Self.recyclerIndex : tiles.firstIndex { $0.rect.contains(p) }
        if hit == 0, event.modifierFlags.contains(.option) { NextDockController.shared.toggleLowered(); return }
        selected = hit; needsDisplay = true
        guard event.clickCount >= 2, let hit else { return }
        if hit == Self.recyclerIndex { openTrash() } else { tiles[hit].action?() }
    }

    /// VoiceOver: every tile by name and the Recycler, each doing what a double-click does.
    /// Held until the next question: the accessibility server keeps no reference of its own.
    private var axParts: [AccessibleHotspot] = []
    /// A group, so VoiceOver asks it for the controls it paints: a view with no subviews that
    /// is no element of its own was skipped, and the window read "content is empty".
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityChildren() -> [Any]? {
        layoutTiles()
        let time = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .short)
        axParts = tiles.map { t in
            let h = AccessibleHotspot.make(in: self, label: t.isClock ? "Clock, \(time)" : t.label, rect: t.rect) { t.action?() }
            h.setAccessibilityEnabled(t.action != nil)
            return h
        } + [AccessibleHotspot.make(in: self, label: "Recycler", rect: recyclerRect) { [weak self] in self?.openTrash() }]
        return axParts
    }

    // MARK: Context menu (right-click) — "Change Icon…" per dock tile.

    override func rightMouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        layoutTiles()
        guard let t = tiles.first(where: { $0.rect.contains(p) }), let name = t.icon, !t.isClock else { return }
        let menu = NSMenu()
        let item = NSMenuItem(title: "Change Icon\u{2026}", action: #selector(changeIcon(_:)), keyEquivalent: "")
        item.target = self; item.representedObject = name
        menu.addItem(item)
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    @objc private func changeIcon(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        NextDockView.pickIcon { path, fill in
            var d = (UserDefaults.standard.dictionary(forKey: "nextDockIconOverrides") as? [String: String]) ?? [:]
            d[name] = path
            UserDefaults.standard.set(d, forKey: "nextDockIconOverrides")
            var f = (UserDefaults.standard.dictionary(forKey: "nextDockIconFill") as? [String: Bool]) ?? [:]
            f[name] = fill
            UserDefaults.standard.set(f, forKey: "nextDockIconFill")
            self.needsDisplay = true
        }
    }

    static func iconOverride(_ name: String) -> String? {
        (UserDefaults.standard.dictionary(forKey: "nextDockIconOverrides") as? [String: String])?[name]
    }
    /// Whether a "Change Icon…" pick should fill the whole cell (true) or sit inset (false).
    static func iconFill(_ name: String) -> Bool {
        (UserDefaults.standard.dictionary(forKey: "nextDockIconFill") as? [String: Bool])?[name] ?? true
    }

    /// Shared icon picker used by both docks' and the running-app tiles' "Change Icon…": shows the
    /// bundled NeXT "Fleet" set in a grid, with a "Ganze Fläche füllen" checkbox and an "Eigene…"
    /// file-picker fallback. `done(path, fillWhole)`.
    static func pickIcon(_ done: @escaping (String, Bool) -> Void) {
        NextIconPickerController.shared.present(done: done)
    }
}
