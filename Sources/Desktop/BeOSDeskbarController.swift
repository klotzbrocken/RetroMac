import AppKit

/// BeOS "Deskbar" for the "BeOS Classic" theme (Lastenheft 33): fixed bottom left and always
/// compact, as R5's `B_DESKBAR_LEFT_BOTTOM`. Status row (Mailbox, Processor, Pac-Man, clock) on
/// top, the yellow grip, then the Be logo, which opens the Be menu, and the blackboard, which
/// opens the running apps; both menus open above their button (BeOSMenu).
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

    /// QA (RETROMAC_OPEN_TASK_OVERFLOW): the blackboard's app list, as its button opens it.
    func openAppList() -> Bool {
        guard let view, window?.isVisible == true else { return false }
        view.toggleAppList()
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
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: BeOSDeskbarView.barWidth, height: BeOSDeskbarView.barHeight),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.level = NSWindow.Level(rawValue: 24)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.title = "Deskbar"   // what VoiceOver calls it; nothing shows it
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            panel.hidesOnDeactivate = false
            self.window = panel
        }
        // A display added, unplugged or rearranged: back to the corner (reposition).
        if screenObserver == nil {
            screenObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.reposition() }
        }

        let v = BeOSDeskbarView(theme: theme)
        window?.contentView = v
        self.view = v
        reposition()
        window?.orderFront(nil)
    }

    /// Bottom left of the main display (the one with the menu bar); once that display is unplugged,
    /// the same corner of the one that remains. Old corner settings are ignored. The physical
    /// bottom, as the WarpCenter: the Mac's Dock is put away a moment after the theme starts, and
    /// a visible frame read before that left the bar 90 pt up.
    private func reposition() {
        guard let window = window, let view = view, let screen = NSScreen.screens.first else { return }
        let f = screen.frame
        let size = NSSize(width: BeOSDeskbarView.barWidth, height: BeOSDeskbarView.barHeight)
        window.setFrame(NSRect(origin: NSPoint(x: f.minX, y: f.minY), size: size), display: true)
        view.frame = NSRect(origin: .zero, size: size)
        view.needsDisplay = true
    }
}

// MARK: - Deskbar view

final class BeOSDeskbarView: NSView {

    static let barWidth: CGFloat = 164
    private static let pad: CGFloat = 2
    private static let statusH: CGFloat = 40
    private static let gripH: CGFloat = 6
    private static let headerH: CGFloat = 40
    static let barHeight: CGFloat = pad + statusH + gripH + headerH + pad
    /// The Be logo's button takes about two thirds of the row, the blackboard the rest (template).
    private static let logoW: CGFloat = 106

    private let theme: ThemeBundle
    private var beLogo: NSImage?
    private var statusCPU: NSImage?
    private var statusMail: NSImage?
    private var statusPac: NSImage?
    private var clockTimer: Timer?
    private var appObservers: [NSObjectProtocol] = []
    /// The button whose menu is open: its face darkens, as the template shows the open blackboard.
    private enum Button { case be, tafel }
    private var openButton: Button?

    private var cpuRect = NSRect.zero
    private var mailRect = NSRect.zero
    private var pacRect = NSRect.zero
    private var clockRect = NSRect.zero

    private let faceColor  = NSColor(calibratedWhite: 0.85, alpha: 1)
    private let openFace   = NSColor(calibratedWhite: 0.60, alpha: 1)
    private let lightBevel = NSColor(calibratedWhite: 1.0, alpha: 1)
    private let darkBevel  = NSColor(calibratedWhite: 0.50, alpha: 1)
    private let sunkenFace = NSColor(calibratedWhite: 0.74, alpha: 1)
    private let yellowTab  = NSColor(calibratedRed: 1.0, green: 0.81, blue: 0.30, alpha: 1)

    private func dimg(_ name: String) -> NSImage? {
        NSImage(contentsOf: theme.url.appendingPathComponent("deskbar/\(name)"))
    }

    init(theme: ThemeBundle) {
        self.theme = theme
        super.init(frame: NSRect(x: 0, y: 0, width: Self.barWidth, height: Self.barHeight))
        beLogo = dimg("be-logo.png")
        statusCPU = dimg("status-cpu.png")
        statusMail = dimg("status-mail.png")
        statusPac = dimg("pac.icns")
        startClock()
        // The running apps follow launches, quits and window changes while their menu is open.
        let ws = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            appObservers.append(ws.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.refreshAppList() })
        }
        appObservers.append(NotificationCenter.default.addObserver(forName: .windowsChanged, object: nil, queue: .main) { [weak self] _ in self?.refreshAppList() })
        KDEApps.prepare()
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func tearDown() {
        clockTimer?.invalidate(); clockTimer = nil
        appObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0); NotificationCenter.default.removeObserver($0) }
        appObservers = []
    }
    deinit { tearDown() }

    private func startClock() {
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in self?.needsDisplay = true }
        RunLoop.main.add(t, forMode: .common); clockTimer = t
    }

    private var statusRect: NSRect { NSRect(x: Self.pad, y: Self.pad, width: bounds.width - 2 * Self.pad, height: Self.statusH) }
    private var gripRect: NSRect { NSRect(x: Self.pad, y: statusRect.maxY, width: statusRect.width, height: Self.gripH) }
    private var beRect: NSRect { NSRect(x: Self.pad, y: gripRect.maxY, width: Self.logoW, height: Self.headerH) }
    private var tafelRect: NSRect { NSRect(x: beRect.maxX, y: gripRect.maxY, width: bounds.width - Self.pad - beRect.maxX, height: Self.headerH) }

    override func draw(_ dirtyRect: NSRect) {
        faceColor.setFill(); bounds.fill()
        drawBevel(bounds, raised: true)
        drawStatus()

        // The yellow grip between the tray and the buttons.
        let g = gripRect
        yellowTab.setFill(); g.fill()
        darkBevel.setFill()
        var gx = g.minX + 5
        while gx < g.maxX - 4 { NSRect(x: gx, y: g.midY - 0.75, width: 1.5, height: 1.5).fill(); gx += 4 }

        // The Be logo's button, its logo at its own aspect (127 × 38).
        let b = beRect
        (openButton == .be ? openFace : faceColor).setFill(); b.fill()
        drawBevel(b, raised: true)
        if let logo = beLogo {
            let ar = logo.size.width / max(1, logo.size.height)
            var w = b.width - 18, h = w / ar
            if h > b.height - 12 { h = b.height - 12; w = h * ar }
            let dst = backingAligned(NSRect(x: b.midX - w / 2, y: b.midY - h / 2, width: w, height: h))
            logo.draw(in: dst, from: .zero, operation: .sourceOver, fraction: 1.0, respectFlipped: true, hints: nil)
        }

        // The blackboard's button.
        let t = tafelRect
        (openButton == .tafel ? openFace : faceColor).setFill(); t.fill()
        drawBevel(t, raised: true)
        drawTafel(in: t)
    }

    private func backingAligned(_ r: NSRect) -> NSRect { backingAlignedRect(r, options: .alignAllEdgesNearest) }

    /// Tray: Mailbox, Processor and Pac-Man from the left, the clock at the right.
    private func drawStatus() {
        let s = statusRect
        sunkenFace.setFill(); s.fill()
        drawBevel(s, raised: false)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont(name: "Helvetica-Bold", size: 14) ?? .boldSystemFont(ofSize: 14),
            .foregroundColor: NSColor(calibratedWhite: 0.12, alpha: 1)]
        let str = clockString
        let cs = str.size(withAttributes: attrs)
        let iconSz: CGFloat = 26, gap: CGFloat = 6, edge: CGFloat = 5
        mailRect = backingAligned(NSRect(x: s.minX + edge, y: s.midY - iconSz / 2, width: iconSz, height: iconSz))
        cpuRect  = backingAligned(NSRect(x: mailRect.maxX + gap, y: s.midY - iconSz / 2, width: iconSz, height: iconSz))
        pacRect  = backingAligned(NSRect(x: cpuRect.maxX + gap, y: s.midY - iconSz / 2, width: iconSz, height: iconSz))
        let clockX = s.maxX - edge - 2 - cs.width
        clockRect = NSRect(x: clockX - 4, y: s.midY - cs.height / 2 - 3, width: cs.width + 8, height: cs.height + 6)
        str.draw(at: NSPoint(x: clockX, y: (s.midY - cs.height / 2).rounded()), withAttributes: attrs)
        statusMail?.draw(in: mailRect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        statusCPU?.draw(in: cpuRect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        if let p = statusPac {
            p.draw(in: pacRect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        } else {
            drawPacManIcon(pacRect)
        }
    }

    private var clockString: String {
        let fmt = DateFormatter(); fmt.dateFormat = AppSettings.applyClockFormat("h:mm a")
        return fmt.string(from: Date())
    }

    /// The blackboard, drawn for RetroMac after the Lastenheft 33 template: a slanted green board
    /// with a pale chalk rim and a dark outline, on a brown leg.
    private func drawTafel(in r: NSRect) {
        let w: CGFloat = 28, h: CGFloat = 12, slant: CGFloat = 3
        let x = (r.midX - (w + slant) / 2).rounded(), y = (r.midY - 9).rounded()
        func board(_ inset: CGFloat) -> NSBezierPath {
            let p = NSBezierPath()
            p.move(to: NSPoint(x: x + inset + 1, y: y + inset))
            p.line(to: NSPoint(x: x + w - inset, y: y + inset))
            p.line(to: NSPoint(x: x + w + slant - inset - 1, y: y + h - inset))
            p.line(to: NSPoint(x: x + slant + inset, y: y + h - inset))
            p.close()
            return p
        }
        NSColor.fromHex("#293E39").setFill(); board(0).fill()
        NSColor.fromHex("#222222").setStroke(); let o = board(0.5); o.lineWidth = 1; o.stroke()
        NSColor.fromHex("#78AC8B").setStroke(); let rim = board(2.5); rim.lineWidth = 1; rim.stroke()
        NSColor.fromHex("#946F3C").setFill()
        NSRect(x: x + w - 6, y: y + h, width: 1.5, height: 5).fill()
        NSRect(x: x + w - 6, y: y + h + 4, width: 5, height: 1.5).fill()
    }

    private func drawPacManIcon(_ r: NSRect) {
        let d = r.insetBy(dx: 2, dy: 2)
        NSColor(calibratedRed: 1.0, green: 0.82, blue: 0.0, alpha: 1).setFill()
        NSBezierPath(ovalIn: d).fill()
        let p = NSBezierPath()
        p.move(to: NSPoint(x: d.midX, y: d.midY))
        p.line(to: NSPoint(x: d.maxX + 1, y: d.midY - d.height * 0.32))
        p.line(to: NSPoint(x: d.maxX + 1, y: d.midY + d.height * 0.32))
        p.close()
        sunkenFace.setFill(); p.fill()
        NSColor.black.setFill()
        NSBezierPath(ovalIn: NSRect(x: d.midX - 1.5, y: d.minY + d.height * 0.22, width: 3, height: 3)).fill()
    }

    private func drawBevel(_ r: NSRect, raised: Bool) {
        let top = raised ? lightBevel : darkBevel
        let bot = raised ? darkBevel : lightBevel
        top.setFill()
        NSRect(x: r.minX, y: r.minY, width: r.width, height: 1).fill()
        NSRect(x: r.minX, y: r.minY, width: 1, height: r.height).fill()
        bot.setFill()
        NSRect(x: r.minX, y: r.maxY - 1, width: r.width, height: 1).fill()
        NSRect(x: r.maxX - 1, y: r.minY, width: 1, height: r.height).fill()
    }

    // MARK: Interaction

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if beRect.contains(p) { toggleBeMenu() }
        else if tafelRect.contains(p) { toggleAppList() }
        else if clockRect.contains(p) { ClockWidgetController.shared.toggle() }
        else if cpuRect.contains(p) { CPUMonitorController.shared.toggle() }
        else if pacRect.contains(p) { PacmanGame.launch() }
        else if mailRect.contains(p) { AppLauncher.launchOrActivate(bundleID: "com.apple.mail") }
    }

    func toggleBeMenu() { toggle(.be, title: "Be Menu") { [weak self] in self?.buildBeMenu() ?? [] } }
    func toggleAppList() { toggle(.tafel, title: "Running Applications", submenusOnClick: true) { [weak self] in self?.appListItems() ?? [] } }

    private func toggle(_ button: Button, title: String, submenusOnClick: Bool = false, items: () -> [BeOSMenuItem]) {
        let ctrl = BeOSMenuController.shared
        let wasThis = ctrl.isOpen && openButton == button
        ctrl.dismissAll()
        if wasThis { return }
        openButton = button; needsDisplay = true
        ctrl.ignoreClickWindow = window
        ctrl.onDismiss = { [weak self] in self?.openButton = nil; self?.needsDisplay = true }
        ctrl.show(items(), title: title, above: anchor(for: button), submenusOnClick: submenusOnClick)
    }

    /// The menu stands on the Deskbar's top edge, left-aligned with its button (template).
    private func anchor(for button: Button) -> NSRect {
        let r = button == .be ? beRect : tafelRect
        let inScreen = window?.convertToScreen(convert(r, to: nil)) ?? r
        let top = window?.frame.maxY ?? inScreen.maxY
        return NSRect(x: inScreen.minX, y: top - 1, width: inScreen.width, height: 1)
    }

    /// An app launched or quit, or a window came or went, while the app list is open: it is
    /// built again, so it never offers an app that is gone. A window submenu is closed with it.
    private func refreshAppList() {
        guard openButton == .tafel, BeOSMenuController.shared.isOpen else { return }
        let ctrl = BeOSMenuController.shared
        guard !ctrl.hasSubmenu else { return }   // leave the open window list alone while it is used
        ctrl.show(appListItems(), title: "Running Applications", above: anchor(for: .tafel), submenusOnClick: true, keepOpen: true)
    }

    /// VoiceOver: the Be button, the app list, the tray and the clock, each doing what a click does.
    /// Held until the next question: the accessibility server keeps no reference of its own.
    private var axParts: [AccessibleHotspot] = []
    /// A group, so VoiceOver asks it for the controls it paints: a view with no subviews that
    /// is no element of its own was skipped, and the window read "content is empty".
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityChildren() -> [Any]? {
        let parts: [(String, NSRect, () -> Void)] = [
            ("Mail", mailRect, { AppLauncher.launchOrActivate(bundleID: "com.apple.mail") }),
            ("Processor", cpuRect, { CPUMonitorController.shared.toggle() }),
            ("Pac-Man", pacRect, { PacmanGame.launch() }),
            ("Clock, \(clockString)", clockRect, { ClockWidgetController.shared.toggle() }),
            ("Be Menu", beRect, { [weak self] in self?.toggleBeMenu() }),
            ("Running Applications", tafelRect, { [weak self] in self?.toggleAppList() }),
        ]
        axParts = parts.filter { !$0.1.isEmpty }.map { AccessibleHotspot.make(in: self, label: $0.0, rect: $0.1, press: $0.2) }
        return axParts
    }

    // MARK: App list (the blackboard)

    static func runningApps() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier && ShowcaseFilter.allows($0) }
            .sorted { ($0.localizedName ?? "").localizedCaseInsensitiveCompare($1.localizedName ?? "") == .orderedAscending }
    }

    /// An app's menu picture: its 48-px theme drawing (icons/mini), else its themed icon.
    private func appIcon(_ bundleID: String?, pid: pid_t? = nil, path: String? = nil) -> NSImage? {
        if bundleID == "com.apple.finder" { return KDEMenus.mini("globe.png") }   // Tracker
        return KDEMenus.miniIcon(bundleID: bundleID, pid: pid, path: path)
    }

    /// Tracker first, then every running app once. A click on an app opens its windows, minimized
    /// and hidden ones with a grey window picture, then Hide All, Show All and Close All, as R5
    /// listed a team's windows. Without Accessibility there are no windows to list, so a click on
    /// an app switches to it.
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
                item = .action(name, icon: icon, bundleID: bid) { app.unhide(); app.activate(options: [.activateAllWindows]) }
            } else {
                var sub = own.map { w in
                    BeOSMenuItem.action(w.title, icon: Self.windowIcon(front: w.isFocused && app.isActive, hidden: w.isMinimized || app.isHidden)) {
                        app.unhide(); tracker.activate(w)
                    }
                }
                sub.append(.separator())
                sub.append(.action("Hide All") { app.hide() })
                sub.append(.action("Show All", enabled: app.isHidden || own.contains { $0.isMinimized }) {
                    app.unhide()
                    own.filter(\.isMinimized).forEach { AXUIElementSetAttributeValue($0.window, kAXMinimizedAttribute as CFString, kCFBooleanFalse) }
                    app.activate(options: [.activateAllWindows])
                })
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

    /// The little window picture in the window list (template): white with a yellow tab line for
    /// the front window, a grey line for the others, all grey for a minimized or hidden one.
    static func windowIcon(front: Bool, hidden: Bool) -> NSImage {
        NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            let r = NSRect(x: 2, y: 3, width: 14, height: 13)
            (hidden ? NSColor(calibratedWhite: 0.62, alpha: 1) : .white).setFill(); r.fill()
            (front ? NSColor.fromHex("#FFCB00") : NSColor(calibratedWhite: hidden ? 0.45 : 0.72, alpha: 1)).setFill()
            NSRect(x: r.minX, y: r.minY, width: r.width, height: 2).fill()
            NSColor(calibratedWhite: 0.25, alpha: 1).setStroke()
            NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5)).stroke()
            return true
        }
    }

    // MARK: Be menu

    private func buildBeMenu() -> [BeOSMenuItem] {
        let replicantsOpen = ClockWidgetController.shared.isOpen || CPUMonitorController.shared.isOpen
        var items: [BeOSMenuItem] = [
            .action("About BeOS") { [weak self] in self?.beAbout() },
            .action("Find…") { NSWorkspace.shared.showSearchResults(forQueryString: "") },
            // The replicants are the clock and Pulse: shown with their tab to drag them by, or put away.
            .action(replicantsOpen ? "Hide Replicants" : "Show Replicants") {
                if replicantsOpen {
                    if ClockWidgetController.shared.isOpen { ClockWidgetController.shared.close() }
                    if CPUMonitorController.shared.isOpen { CPUMonitorController.shared.close() }
                } else {
                    ClockWidgetController.shared.userShow(); CPUMonitorController.shared.show()
                }
            },
            .action("Configure Be Menu…") { DesktopLauncher.openFolder(Self.beMenuFolder()) },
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
        // The Mac's own list of recently used apps: a closed app stays in it.
        let recentApps: [BeOSMenuItem] = AppleMenuController.sharedList("RecentApplications").prefix(12).map { e in
            .action(e.title, icon: appIcon(Bundle(path: e.path)?.bundleIdentifier, path: e.path), bundleID: Bundle(path: e.path)?.bundleIdentifier) {
                NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: e.path), configuration: .init())
            }
        }
        items.append(.submenu("Recent Documents", recentDocs.isEmpty ? [.action("None", enabled: false) {}] : recentDocs))
        items.append(.submenu("Recent Applications", recentApps.isEmpty ? [.action("None", enabled: false) {}] : recentApps))
        items.append(.separator())
        items.append(.submenu("Applications", icon: dimg("folder-app.png"), applicationsItems()))
        items.append(.separator())
        items += favoriteItems()
        return items
    }

    /// Every installed app, so one that never ran can be started (Lastenheft 33, acceptance 3).
    private func applicationsItems() -> [BeOSMenuItem] {
        let apps = KDEApps.apps()
        guard !apps.isEmpty else { return [.action("None", enabled: false) {}] }
        return apps.map { a in
            .action(a.title, icon: appIcon(a.bundleID, path: a.path), bundleID: a.bundleID) { KDEApps.open(a) }
        }
    }

    /// The Be menu's own folder, as R5 kept it in ~/config/be: whatever lies in it is listed at
    /// the bottom of the menu, and Configure Be Menu… opens it. It starts with Home, Documents
    /// and Downloads.
    static func beMenuFolder() -> URL {
        let fm = FileManager.default
        let dir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("RetroMac/Be Menu", isDirectory: true)
        if !fm.fileExists(atPath: dir.path) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            var seeds: [(String, URL)] = [("Home", fm.homeDirectoryForCurrentUser)]
            if let d = fm.urls(for: .documentDirectory, in: .userDomainMask).first { seeds.append(("Documents", d)) }
            if let d = fm.urls(for: .downloadsDirectory, in: .userDomainMask).first { seeds.append(("Downloads", d)) }
            for (name, target) in seeds { try? fm.createSymbolicLink(at: dir.appendingPathComponent(name), withDestinationURL: target) }
        }
        return dir
    }

    private func favoriteItems() -> [BeOSMenuItem] {
        let fm = FileManager.default
        let dir = Self.beMenuFolder()
        let names = ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).filter { !$0.hasPrefix(".") }
        // Home, Documents, Downloads in that order, as the template shows them; the rest A to Z.
        let fixed = ["Home", "Documents", "Downloads"]
        let sorted = fixed.filter(names.contains) + names.filter { !fixed.contains($0) }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return sorted.map { name in
            let url = dir.appendingPathComponent(name).resolvingSymlinksInPath()
            let title = name.hasSuffix(".app") ? String(name.dropLast(4)) : name
            let icon: NSImage?
            if url.pathExtension == "app" { icon = appIcon(Bundle(url: url)?.bundleIdentifier, path: url.path) }
            else if url.hasDirectoryPath || (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                icon = dimg(name == "Home" ? "folder-home.png" : name == "Downloads" ? "folder-downloads.png" : "folder-docs.png")
            } else { icon = NSWorkspace.shared.icon(forFile: url.path) }
            return .action(title, icon: icon) {
                if url.pathExtension == "app" { NSWorkspace.shared.openApplication(at: url, configuration: .init()) }
                else if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { DesktopLauncher.openFolder(url) }
                else { NSWorkspace.shared.open(url) }
            }
        }
    }

    private func beAbout() {
        let a = NSAlert(); a.messageText = "About BeOS"
        a.informativeText = "BeOS theme for RetroMac.\n\nThe Media OS — Be Incorporated, 1991–2001.\nRunning on macOS \(ProcessInfo.processInfo.operatingSystemVersionString)."
        if let logo = beLogo { a.icon = logo }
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
