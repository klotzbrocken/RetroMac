import AppKit

/// BeOS R5's Deskbar for the "BeOS Classic" theme, fixed in the bottom-left corner and always
/// compact (`B_DESKBAR_LEFT_BOTTOM`, Lastenheft 33): the Be button opens the Be menu, the
/// blackboard beside it the list of running apps with their windows, and the status row below
/// holds the tray and the clock. Both menus open above their button (see BeOSMenu).
final class BeOSDeskbarController {

    static let shared = BeOSDeskbarController()

    private var window: NSPanel?
    private var view: BeOSDeskbarView?
    private var screenObserver: NSObjectProtocol?

    /// The launcher shortcut on BeOS: the Be menu, as the Be button opens it.
    func openBeMenu() -> Bool {
        guard let view, window?.isVisible == true else { return false }
        view.toggleBeMenu()
        return true
    }

    private init() {}

    func update() {
        // Note: for BeOS the Deskbar IS the dock (dockStyle "deskbar" → no DockView),
        // so it must show even in dock-only mode — do NOT gate it on dockOnly.
        guard let theme = ThemeManager.shared.activeTheme, theme.config.isDeskbar else {
            hide()
            return
        }
        show(theme: theme)
    }

    func hide() {
        BeOSMenuController.shared.dismissAll()
        // Leaving the BeOS theme: fully tear down its widgets (release WKWebView +
        // JS context), not just orderOut — otherwise they stay warm in the background.
        CPUMonitorController.shared.destroy()
        AppFolderController.shared.destroy()
        view?.tearDown()
        window?.orderOut(nil)
        window = nil
        view = nil
        if let o = screenObserver { NotificationCenter.default.removeObserver(o); screenObserver = nil }
    }

    private func show(theme: ThemeBundle) {
        if window == nil {
            let panel = NSPanel(contentRect: NSRect(origin: .zero, size: BeOSDeskbarView.size),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.level = NSWindow.Level(rawValue: 24)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.title = "Deskbar"   // what VoiceOver calls it; nothing shows it
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            panel.hidesOnDeactivate = false
            self.window = panel
        }
        // A display added, removed or rearranged: back into the corner of what is left.
        if screenObserver == nil {
            screenObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.reposition() }
        }
        view?.tearDown()
        let v = BeOSDeskbarView(theme: theme)
        window?.contentView = v
        self.view = v
        reposition()
        window?.orderFront(nil)
    }

    /// The physical bottom-left of the main display (the Mac's Dock is put away under this theme,
    /// so its visible frame could still leave the Dock's height free while it goes).
    private func reposition() {
        guard let window, let screen = NSScreen.screens.first else { return }
        BeOSMenuController.shared.dismissAll()
        window.setFrame(NSRect(origin: screen.frame.origin, size: BeOSDeskbarView.size), display: true)
    }
}

// MARK: - Deskbar view

/// Drawn in Be pixels, measured off the R5 corner layout (120 × 44), and scaled up as a whole.
final class BeOSDeskbarView: NSView {

    static let scale: CGFloat = 1.375
    static let size = NSSize(width: 120 * scale, height: 44 * scale)

    // Be-pixel geometry (flipped, origin top left).
    private let beRect = NSRect(x: 0, y: 1, width: 60, height: 22)
    private let tafelRect = NSRect(x: 60, y: 1, width: 59, height: 22)
    private let statusRect = NSRect(x: 0, y: 23, width: 119, height: 21)
    private let cpuRect = NSRect(x: 8, y: 27, width: 16, height: 16)
    private let pacRect = NSRect(x: 26, y: 27, width: 16, height: 16)
    private let mailRect = NSRect(x: 45, y: 27, width: 16, height: 16)
    private let clockRect = NSRect(x: 64, y: 26, width: 50, height: 18)

    private let theme: ThemeBundle
    private var beButton: NSImage?
    private var tafel: NSImage?
    private var trayCPU: NSImage?
    private var trayMail: NSImage?
    private var trayPac: NSImage?
    private var clockTimer: Timer?
    private var openButton: NSRect?   // the button whose menu is open draws pressed

    private static let face  = NSColor(calibratedWhite: 216 / 255, alpha: 1)
    private static let light = NSColor(calibratedWhite: 240 / 255, alpha: 1)
    private static let shade = NSColor(calibratedWhite: 184 / 255, alpha: 1)
    private static let dark  = NSColor(calibratedWhite: 96 / 255, alpha: 1)
    private static let sunkenEdge = NSColor(calibratedWhite: 128 / 255, alpha: 1)

    private func dimg(_ name: String) -> NSImage? {
        NSImage(contentsOf: theme.url.appendingPathComponent("deskbar/\(name)"))
    }

    init(theme: ThemeBundle) {
        self.theme = theme
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        beButton = dimg("be-button.png")
        tafel = dimg("tafel.png")
        trayCPU = dimg("status-cpu.png")
        trayMail = dimg("tray-mail.png")
        trayPac = dimg("pac.icns")
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in self?.needsDisplay = true }
        RunLoop.main.add(t, forMode: .common); clockTimer = t
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func tearDown() { clockTimer?.invalidate(); clockTimer = nil }
    deinit { tearDown() }

    private func toView(_ r: NSRect) -> NSRect {
        NSRect(x: r.minX * Self.scale, y: r.minY * Self.scale, width: r.width * Self.scale, height: r.height * Self.scale)
    }
    private func toScreen(_ r: NSRect) -> NSRect {
        window?.convertToScreen(convert(toView(r), to: nil)) ?? toView(r)
    }

    private var clockString: String {
        let fmt = DateFormatter(); fmt.dateFormat = AppSettings.applyClockFormat("h:mm a")
        return fmt.string(from: Date())
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current else { return }
        ctx.saveGraphicsState()
        ctx.imageInterpolation = .none
        let xf = NSAffineTransform(); xf.scale(by: Self.scale); xf.concat()

        Self.face.setFill(); NSRect(x: 0, y: 0, width: 120, height: 44).fill()
        Self.dark.setFill()
        NSRect(x: 0, y: 0, width: 120, height: 1).fill()
        NSRect(x: 119, y: 0, width: 1, height: 44).fill()

        for b in [beRect, tafelRect] {
            let pressed = openButton == b
            (pressed ? Self.shade : Self.face).setFill(); b.fill()
            bevel(b, raised: !pressed)
        }
        bevel(statusRect, raised: true)
        if let img = beButton {
            img.draw(in: NSRect(x: 8, y: 2, width: 43, height: 18), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        tafel?.draw(in: NSRect(x: 81, y: 4, width: 16, height: 16), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)

        // Grip dots, then the sunken tray field that runs to the screen edge.
        Self.sunkenEdge.setFill()
        var gy: CGFloat = 25
        while gy < 44 { NSRect(x: 2, y: gy, width: 1, height: 1).fill(); gy += 3 }
        let field = NSRect(x: 5, y: 25, width: 112, height: 19)
        Self.shade.setFill(); field.fill()
        Self.sunkenEdge.setFill()
        NSRect(x: field.minX, y: field.minY, width: field.width, height: 1).fill()
        NSRect(x: field.minX, y: field.minY, width: 1, height: field.height).fill()
        Self.light.setFill(); NSRect(x: field.maxX - 1, y: field.minY + 1, width: 1, height: field.height - 1).fill()

        for (img, r) in [(trayCPU, cpuRect), (trayPac, pacRect), (trayMail, mailRect)] {
            img?.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        ctx.restoreGraphicsState()

        // The clock in real points, so the text stays sharp: Swiss 721 at 10 Be px, right-aligned at 109.
        let font = NSFont(name: "Helvetica", size: 10 * Self.scale) ?? .systemFont(ofSize: 10 * Self.scale)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
        let s = clockString, sz = s.size(withAttributes: attrs)
        s.draw(at: NSPoint(x: 109 * Self.scale - sz.width, y: 35 * Self.scale - sz.height / 2), withAttributes: attrs)
    }

    private func bevel(_ r: NSRect, raised: Bool) {
        (raised ? Self.light : Self.shade).setFill()
        NSRect(x: r.minX, y: r.minY, width: r.width, height: 1).fill()
        NSRect(x: r.minX, y: r.minY, width: 1, height: r.height).fill()
        (raised ? Self.shade : Self.light).setFill()
        NSRect(x: r.minX, y: r.maxY - 1, width: r.width, height: 1).fill()
        NSRect(x: r.maxX - 1, y: r.minY, width: 1, height: r.height).fill()
    }

    // MARK: Interaction

    override func mouseDown(with event: NSEvent) {
        let v = convert(event.locationInWindow, from: nil)
        let p = NSPoint(x: v.x / Self.scale, y: v.y / Self.scale)
        if beRect.contains(p) { toggleBeMenu() }
        else if tafelRect.contains(p) { toggleAppList() }
        else if cpuRect.contains(p) { CPUMonitorController.shared.toggle() }
        else if pacRect.contains(p) { PacmanGame.launch() }
        else if mailRect.contains(p) { AppLauncher.launchOrActivate(bundleID: "com.apple.mail") }
        else if clockRect.contains(p) { ClockWidgetController.shared.toggle() }
    }

    func toggleBeMenu() { toggle(beRect, title: "Be Menu") { [weak self] in self?.buildBeMenu() ?? [] } }
    func toggleAppList() { toggle(tafelRect, title: "Applications") { [weak self] in self?.appListItems() ?? [] } }

    private func toggle(_ button: NSRect, title: String, items: () -> [BeOSMenuItem]) {
        let ctrl = BeOSMenuController.shared
        let wasThis = ctrl.isOpen && openButton == button
        ctrl.dismissAll()
        if wasThis { return }
        openButton = button; needsDisplay = true
        ctrl.ignoreClickWindow = window
        ctrl.onDismiss = { [weak self] in self?.openButton = nil; self?.needsDisplay = true }
        ctrl.show(items(), title: title, above: toScreen(button))
    }

    /// VoiceOver: the Be button, the app list, the tray and the clock, each doing what a click does.
    /// Held until the next question: the accessibility server keeps no reference of its own.
    private var axParts: [AccessibleHotspot] = []
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityChildren() -> [Any]? {
        let parts: [(String, NSRect, () -> Void)] = [
            ("Be Menu", beRect, { [weak self] in self?.toggleBeMenu() }),
            ("Applications", tafelRect, { [weak self] in self?.toggleAppList() }),
            ("Processor", cpuRect, { CPUMonitorController.shared.toggle() }),
            ("Pac-Man", pacRect, { PacmanGame.launch() }),
            ("Mail", mailRect, { AppLauncher.launchOrActivate(bundleID: "com.apple.mail") }),
            ("Clock, \(clockString)", clockRect, { ClockWidgetController.shared.toggle() }),
        ]
        axParts = parts.map { AccessibleHotspot.make(in: self, label: $0.0, rect: toView($0.1), press: $0.2) }
        return axParts
    }

    // MARK: App list (the blackboard)

    static func runningApps() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier && ShowcaseFilter.allows($0) }
            .sorted { ($0.localizedName ?? "").localizedCaseInsensitiveCompare($1.localizedName ?? "") == .orderedAscending }
    }

    private func appIcon(_ bundleID: String?, pid: pid_t? = nil) -> NSImage? {
        KDEMenus.miniIcon(bundleID: bundleID, pid: pid)
    }

    /// Tracker first, then every running app once. An app's windows, minimized ones included,
    /// sit in its submenu with Hide All, Show All and Close All, as R5 listed a team's windows.
    /// Without Accessibility there are no windows to list, so an app row switches to the app.
    private func appListItems() -> [BeOSMenuItem] {
        let tracker = MinimizedWindowTracker.shared
        let windows = tracker.isLimited ? [] : tracker.allWindows.filter { !$0.isAppLevel }
        var items: [BeOSMenuItem] = []
        for app in Self.runningApps() {
            let bid = app.bundleIdentifier
            let name = bid == "com.apple.finder" ? "Tracker" : (app.localizedName ?? "App")
            let own = windows.filter { $0.pid == app.processIdentifier && !$0.title.isEmpty }
            let icon = appIcon(bid, pid: app.processIdentifier)
            let item: BeOSMenuItem
            if own.isEmpty {
                item = .action(name, icon: icon, bundleID: bid) { app.activate(options: [.activateAllWindows]) }
            } else {
                var sub = own.map { w in
                    BeOSMenuItem.action(w.title, icon: Self.windowIcon(front: w.isFocused && app.isActive, minimized: w.isMinimized)) {
                        tracker.activate(w)
                    }
                }
                sub.append(.separator())
                sub.append(.action("Hide All") { app.hide() })
                sub.append(.action("Show All", enabled: app.isHidden) { app.unhide(); app.activate(options: [.activateAllWindows]) })
                sub.append(.action("Close All") { own.forEach(Self.close) })
                item = BeOSMenuItem(title: name, icon: icon, kind: .submenu(sub), bundleID: bid)
            }
            if bid == "com.apple.finder" { items.insert(item, at: 0) } else { items.append(item) }
        }
        return items.isEmpty ? [.action("None", enabled: false) {}] : items
    }

    /// Presses a window's close button, as Close All did for each of the team's windows.
    private static func close(_ e: MinimizedWindowTracker.Entry) {
        var button: CFTypeRef?
        if AXUIElementCopyAttributeValue(e.window, kAXCloseButtonAttribute as CFString, &button) == .success, let b = button {
            AXUIElementPerformAction(b as! AXUIElement, kAXPressAction as CFString)
        }
    }

    /// R5's little window picture in the window list: white with a yellow tab line for the front
    /// window, grey for the others, hollow for a minimized one.
    static func windowIcon(front: Bool, minimized: Bool) -> NSImage {
        NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            let r = NSRect(x: 2, y: 3, width: 14, height: 13)
            (minimized ? NSColor(calibratedWhite: 0.85, alpha: 1) : .white).setFill(); r.fill()
            (front ? NSColor.fromHex("#FFCB00") : NSColor(calibratedWhite: 0.72, alpha: 1)).setFill()
            NSRect(x: r.minX, y: r.minY, width: r.width, height: 2).fill()
            NSColor(calibratedWhite: 0.25, alpha: 1).setStroke()
            NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5)).stroke()
            return true
        }
    }

    // MARK: Be menu

    private func buildBeMenu() -> [BeOSMenuItem] {
        KDEApps.prepare()
        let replicantsOpen = ClockWidgetController.shared.isOpen || CPUMonitorController.shared.isOpen
        var items: [BeOSMenuItem] = [
            .action("About BeOS") { [weak self] in self?.beAbout() },
            .action("Find…") { DesktopLauncher.openFolder(FileManager.default.homeDirectoryForCurrentUser) },
            .action(replicantsOpen ? "Hide Replicants" : "Show Replicants") {
                if replicantsOpen {
                    if ClockWidgetController.shared.isOpen { ClockWidgetController.shared.close() }
                    if CPUMonitorController.shared.isOpen { CPUMonitorController.shared.close() }
                } else {
                    ClockWidgetController.shared.userShow(); CPUMonitorController.shared.show()
                }
            },
            .action("Configure Be Menu…") { (NSApp.delegate as? AppDelegate)?.showSettings(tab: .dock) },
            .separator(),
            .action("Restart") { [weak self] in self?.beRestart() },
            .action("Shut Down") { [weak self] in self?.beShutDown() },
            .separator(),
        ]
        let recents = Array(NSDocumentController.shared.recentDocumentURLs.prefix(12))
        let recentDocs: [BeOSMenuItem] = recents.map { url in
            let ic = NSWorkspace.shared.icon(forFile: url.path); ic.size = NSSize(width: 18, height: 18)
            return .action(url.lastPathComponent, icon: ic) { NSWorkspace.shared.open(url) }
        }
        let recentApps: [BeOSMenuItem] = Self.runningApps().map { app in
            .action(app.localizedName ?? "App", icon: appIcon(app.bundleIdentifier, pid: app.processIdentifier), bundleID: app.bundleIdentifier) {
                app.activate(options: [.activateAllWindows])
            }
        }
        items.append(.submenu("Recent Documents", recentDocs.isEmpty ? [.action("None", enabled: false) {}] : recentDocs))
        items.append(.submenu("Recent Applications", recentApps.isEmpty ? [.action("None", enabled: false) {}] : recentApps))
        items.append(.separator())
        let folder = dimg("folder-app.png")
        items.append(.submenu("Applications", icon: folder, applicationsItems()))
        items.append(.submenu("Demos", icon: folder, demoItems()))
        items.append(.submenu("Preferences", icon: folder, preferenceItems()))
        return items
    }

    /// Every installed app, so one that never ran can be started (Lastenheft 33, acceptance 3).
    private func applicationsItems() -> [BeOSMenuItem] {
        let apps = KDEApps.apps()
        guard !apps.isEmpty else { return [.action("None", enabled: false) {}] }
        return apps.map { a in
            .action(a.title, icon: KDEMenus.miniIcon(bundleID: a.bundleID, path: a.path), bundleID: a.bundleID) { KDEApps.open(a) }
        }
    }

    /// RetroMac's own extras, where R5 kept its demo programs.
    private func demoItems() -> [BeOSMenuItem] {
        let mini = { (f: String) in KDEMenus.mini(f) }
        var tv: [BeOSMenuItem] = AppSettings.shared.tvBookmarks.map { bm in
            .action(bm.name, icon: mini("beos_tv.png")) { NotificationCenter.default.post(name: .init("openTVBookmarkTube"), object: bm.id.uuidString) }
        }
        if tv.isEmpty { tv = [.action("No streams", enabled: false) {}] }
        return [
            .action("Applications", icon: mini("appfolder.png")) { AppFolderController.shared.show() },
            .action("Clock", icon: mini("clock.png")) { ClockWidgetController.shared.userShow() },
            .action("Notepad", icon: mini("notes.png")) { NotepadController.shared.show() },
            .action("Pac-Man") { PacmanGame.launch() },
            .action("Pulse", icon: mini("pulse.png")) { CPUMonitorController.shared.show() },
            .submenu("TV", icon: mini("beos_tv.png"), tv),
        ]
    }

    /// R5's preference panels, opened as their macOS counterparts.
    private func preferenceItems() -> [BeOSMenuItem] {
        let panes: [(String, String)] = [
            ("Backgrounds", "com.apple.Wallpaper-Settings.extension"),
            ("Keyboard", "com.apple.Keyboard-Settings.extension"),
            ("Mouse", "com.apple.Mouse-Settings.extension"),
            ("Network", "com.apple.Network-Settings.extension"),
            ("Printers", "com.apple.Print-Scan-Settings.extension"),
            ("Screen", "com.apple.Displays-Settings.extension"),
            ("Sounds", "com.apple.Sound-Settings.extension"),
            ("Time", "com.apple.Date-Time-Settings.extension"),
        ]
        var items: [BeOSMenuItem] = panes.map { name, pane in
            .action(name, icon: KDEMenus.mini("settings.png")) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:\(pane)")!) }
        }
        items.append(.separator())
        items.append(.action("RetroMac", icon: KDEMenus.mini("settings.png")) { (NSApp.delegate as? AppDelegate)?.showSettings(tab: .dock) })
        return items
    }

    private func beAbout() {
        let a = NSAlert(); a.messageText = "About BeOS"
        a.informativeText = "BeOS theme for RetroMac.\n\nThe Media OS — Be Incorporated, 1991–2001.\nRunning on macOS \(ProcessInfo.processInfo.operatingSystemVersionString)."
        if let logo = beButton { a.icon = logo }
        a.addButton(withTitle: "OK"); a.runModal()
    }
    private func beRestart() { if confirm("Restart your computer?") { osa("tell application \"System Events\" to restart") } }
    private func beShutDown() { if confirm("Shut down your computer?") { osa("tell application \"System Events\" to shut down") } }
    private func confirm(_ msg: String) -> Bool {
        let a = NSAlert(); a.messageText = msg; a.informativeText = "All applications will be asked to quit."; a.alertStyle = .warning
        a.addButton(withTitle: "OK"); a.addButton(withTitle: "Cancel"); return a.runModal() == .alertFirstButtonReturn
    }
    private func osa(_ s: String) { var e: NSDictionary?; NSAppleScript(source: s)?.executeAndReturnError(&e) }
}
