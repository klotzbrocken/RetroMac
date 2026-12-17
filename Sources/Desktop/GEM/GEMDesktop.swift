import AppKit

/// Atari TOS 4.04's GEM desktop on a Falcon030 (Lastenheft "Atari TOS 4.04 für RetroMac", revised
/// by "Überarbeitung Atari TOS 4.04"): the menu bar along the top edge, SYSTEM and APPS down the
/// left, TRASH in the bottom left corner, the apps the user pinned down the right, on the blue
/// desktop. APPS is the RetroMac catalogue of every Mac app; folders and disks open in the Finder.
///
/// The bar covers the Mac's menu bar. While the desktop, APPS or a GEM dialog has the focus it
/// carries GEM's menus; with another app in front, a Finder window included, it keeps Desk and
/// shows that app's own menu titles in GEM's font where the real ones are (`RealMenuMirror`).
final class GEMDesktopController {
    static let shared = GEMDesktopController()
    private var bar: NSPanel?
    private var desk: NSPanel?
    /// The other screens' desktops, each with an APPS icon of its own (P2a); the bar stays on the main one.
    private var extraDesks: [NSPanel] = []
    private var observers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    /// The front app's real menus, read and pressed through Accessibility.
    private let mirror = RealMenuMirror("gem")
    private var trashTimer: Timer?
    private(set) var trashFull = false

    static var isActiveTheme: Bool { ThemeManager.shared.activeTheme?.config.chrome?.style == "gem" }

    func update() {
        guard AppSettings.shared.dockEnabled, !AppSettings.shared.dockOnly, Self.isActiveTheme else { hide(); return }
        show()
    }

    func hide() {
        observers.forEach(NotificationCenter.default.removeObserver); observers = []
        workspaceObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver); workspaceObservers = []
        DistributedNotificationCenter.default().removeObserver(self)
        mirror.stop()
        trashTimer?.invalidate(); trashTimer = nil
        GEMRunning.shared.stop()
        if PlatinumMenuController.shared.isOpen { PlatinumMenuController.shared.dismissAll() }
        GEMAppsWindowController.shared.close()
        bar?.orderOut(nil); desk?.orderOut(nil)
        bar = nil; desk = nil
        extraDesks.forEach { $0.orderOut(nil) }; extraDesks = []
    }

    var barView: GEMMenuBarView? { bar?.contentView as? GEMMenuBarView }
    var deskView: GEMDesktopView? { desk?.contentView as? GEMDesktopView }

    /// The keyboard launcher on TOS: APPS, where every program is.
    func openApps() -> Bool {
        guard desk != nil else { return false }
        GEMAppsWindowController.shared.show()
        return true
    }

    private var finderDesktop: Bool { AppSettings.shared.activeDesktopSource == .finder }

    private func show() {
        if bar == nil {
            let b = TopEdgePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            b.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)   // over the Mac's menu bar, as the Amiga's screen bar
            b.isOpaque = true; b.hasShadow = false; b.hidesOnDeactivate = false
            b.acceptsMouseMovedEvents = true
            b.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            b.title = "Menu Bar"   // what VoiceOver calls it
            b.contentView = GEMMenuBarView(frame: .zero)
            bar = b

            desk = Self.makeDesk()

            let nc = NotificationCenter.default, ws = NSWorkspace.shared.notificationCenter
            observers = [
                nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.layout() },
                // A personal icon set or cleared: both pictures of the app follow (P2).
                nc.addObserver(forName: .dockAppsChanged, object: nil, queue: .main) { [weak self] _ in
                    GEMApps.clearIcons(); self?.deskView?.needsDisplay = true; GEMAppsWindowController.shared.view?.needsDisplay = true
                },
                nc.addObserver(forName: GEMRunning.changed, object: nil, queue: .main) { [weak self] note in
                    let paths = note.object as? Set<String> ?? []
                    self?.deskView?.runningChanged(paths); GEMAppsWindowController.shared.view?.runningChanged(paths)
                },
            ]
            workspaceObservers = [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification].map {
                ws.addObserver(forName: $0, object: nil, queue: .main) { [weak self] _ in
                    self?.deskView?.reload()
                    if GEMAppsWindowController.shared.isVisible { GEMAppsWindowController.shared.view?.rescan() }
                }
            }
            DistributedNotificationCenter.default().addObserver(self, selector: #selector(trashChanged),
                                                                name: NSNotification.Name("com.apple.finder.trashdirectory.changed"), object: nil)
            trashTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in self?.refreshTrash() }
            // Another app coming to the front, or one of RetroMac's own windows (a Read Me, a widget), changes the bar.
            mirror.openChanged = { [weak self] slot in self?.barView?.realOpen = slot }
            mirror.start { [weak self] in self?.followFront() }
            GEMRunning.shared.start()
        }
        layout()
        // "My Mac's icons" in Complete the look: the Finder's icons lie there, GEM's bar stays.
        if finderDesktop { desk?.orderOut(nil) } else { desk?.orderFrontRegardless() }
        followFront()
        refreshTrash()
    }

    /// Settings › Desktop resolution: the bar, the desktop and APPS are built again at the new scale.
    func resolutionChanged() {
        GEMChrome.scale = GEMChrome.scale(for: AppSettings.shared.gemResolution)
        TitleBarOverlayController.shared.rebuild()   // the GEM bars over the windows change height too
        guard bar != nil else { return }
        let appsOpen = GEMAppsWindowController.shared.isVisible
        hide()
        update()
        GEMAppsWindowController.shared.view?.rescale()
        if appsOpen { GEMAppsWindowController.shared.show() }
    }

    /// The Desk title on screen: where a minimised window goes, the running programs being listed there.
    var deskTitleScreenRect: NSRect? {
        guard let v = barView, let w = v.window, w.isVisible else { return nil }
        return w.convertToScreen(v.convert(v.rect(0), to: nil))
    }

    /// The bar's height in points: the Atari's 19 units, or the Mac menu bar's when that is
    /// taller, so none of it shows below the rule (the strip under the rule is desktop).
    static func barHeight(on screen: NSScreen) -> CGFloat {
        max(GEMChrome.barHeight * GEMChrome.scale, screen.frame.maxY - screen.visibleFrame.maxY)
    }

    private static func makeDesk() -> NSPanel {
        let d = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        // Under the application windows, not at desktop level, where Sonoma takes a click as "show the desktop".
        d.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.normalWindow)) - 4)
        d.isOpaque = false; d.backgroundColor = .clear; d.hasShadow = false; d.hidesOnDeactivate = false
        d.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        d.title = "Desktop"
        d.contentView = GEMDesktopView(frame: .zero)
        return d
    }

    private func layout() {
        guard let screen = NSScreen.screens.first else { return }
        let h = Self.barHeight(on: screen)
        bar?.setFrame(NSRect(x: screen.frame.minX, y: screen.frame.maxY - h, width: screen.frame.width, height: h), display: true)
        desk?.setFrame(screen.frame, display: false)
        deskView?.top = (h / GEMChrome.scale).rounded(.up)
        deskView?.reload()
        // A desktop for each other screen, built again whenever screens come, go or change.
        extraDesks.forEach { $0.orderOut(nil) }
        extraDesks = desk == nil || finderDesktop ? [] : NSScreen.screens.dropFirst().map { s in
            let d = Self.makeDesk()
            d.setFrame(s.frame, display: false)
            if let v = d.contentView as? GEMDesktopView {
                v.displayID = s.displayUUID ?? "\(s.frame)"
                v.top = ((s.frame.maxY - s.visibleFrame.maxY) / GEMChrome.scale).rounded(.up)   // under the Mac's menu bar there
                v.reload()
            }
            d.orderFrontRegardless()
            return d
        }
        GEMAppsWindowController.shared.keepOnScreen()
    }

    /// GEM's menus while the desktop has the focus: APPS or a GEM dialog in front, the Finder or
    /// RetroMac with no window of theirs in front, or right after a click on the desktop. Any
    /// other app in front keeps the bar with Desk and that app's own titles; RetroMac's other
    /// windows, a full-screen Space, or no Accessibility give the Mac's menu bar back (P2).
    func followFront() {
        guard bar != nil else { return }
        let key = NSApp.keyWindow
        mirror.follow(ownDesktopKey: key == nil || key is GEMWindow || key is GEMDialogPanel || key === desk || key === bar) { [weak self] shown in
            switch shown {
            case .desktop: self?.desktopClicked()
            case .menus(let menus): self?.barView?.appMenus = menus; self?.setBar(true)
            case .macBar: self?.setBar(false)
            }
        }
    }

    func desktopClicked() { barView?.appMenus = nil; setBar(true) }

    /// A click on one of the front app's titles: its real menu opens under GEM's bar.
    func press(_ menu: RealMenu) {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
        mirror.press(pid: pid, slot: menu.slot, element: menu.element)
    }

    private func setBar(_ up: Bool) {
        guard let bar else { return }
        if up { bar.orderFrontRegardless(); barView?.needsDisplay = true } else {
            if PlatinumMenuController.shared.isOpen { PlatinumMenuController.shared.dismissAll() }
            bar.orderOut(nil)
        }
    }

    @objc private func trashChanged() { TrashState.invalidate(); refreshTrash() }
    private func refreshTrash() {
        TrashState.isEmpty { [weak self] empty in
            guard let self, self.trashFull == empty else { return }
            self.trashFull = !empty
            self.deskView?.redraw("trash")
        }
    }

    /// The desktop's colour and pattern changed: the desktop and the strip under the bar repaint.
    func styleChanged() { deskView?.needsDisplay = true; barView?.needsDisplay = true; extraDesks.forEach { $0.contentView?.needsDisplay = true } }

    // MARK: Actions the menus share

    /// Every screen's desktop, the main one first.
    private var desks: [GEMDesktopView] { ([desk].compactMap { $0 } + extraDesks).compactMap { $0.contentView as? GEMDesktopView } }

    /// The desktop whose selected icons the File and Options menus act on. The screens make one
    /// desktop, so at most one of them holds a selection.
    var selectedDesk: GEMDesktopView? { Self.selectedDesk(in: desks) }
    static func selectedDesk(in desks: [GEMDesktopView]) -> GEMDesktopView? { desks.first { !$0.selection.isEmpty } }

    /// A click on one screen's desktop clears the selection on the others, as on one desktop.
    func deskClicked(_ view: GEMDesktopView) { Self.deselect(desks, except: view) }
    static func deselect(_ desks: [GEMDesktopView], except view: GEMDesktopView) {
        for d in desks where d !== view && !d.selection.isEmpty { d.selection = [] }
    }

    /// The item a File command acts on: the APPS window's selection when it is in front, else the desktop's.
    func selectedURLsAndItems() -> (apps: [GEMApp], desk: [GEMDesktopView.Item]) {
        if let w = GEMAppsWindowController.shared.view, w.window?.isKeyWindow == true, let app = w.selectedApp { return ([app], []) }
        return ([], selectedDesk?.selectedItems ?? [])
    }

    func openSelection() {
        let s = selectedURLsAndItems()
        s.apps.forEach(GEMApps.open)
        s.desk.forEach { selectedDesk?.open($0) }
    }

    func showInfo() {
        let s = selectedURLsAndItems()
        if let app = s.apps.first { GEMDialog.info(for: app); return }
        if let item = s.desk.first { GEMDialog.info(for: item) }
    }

    /// Install Application: the chosen apps lie on the desktop as icons. Nothing is copied.
    func installApplication() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.message = L("Choose the applications to install on the desktop")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        deskView?.pin(panel.urls, near: nil)
    }

    /// Locate Application: a folder or an app elsewhere (another disk, a folder of one's own)
    /// joins APPS for good; its apps stay listed, marked unreachable, while its disk is away (P1).
    func locateApplication() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.message = L("Choose an application, or a folder of applications, to add to APPS")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        GEMApps.located = Array(Set(GEMApps.located + panel.urls.map(\.path))).sorted()
        GEMAppsWindowController.shared.show()
    }
}

// MARK: - QA snapshot (RETROMAC_GEM_SNAPSHOT)

extension GEMDesktopController {
    /// Opens APPS with PowerPoint selected when there is one, then draws each part to a PNG.
    func snapshot(to dir: URL) {
        guard openApps() else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            let apps = GEMAppsWindowController.shared.view
            apps?.select(named: "Microsoft PowerPoint")
            func write(_ v: NSView?, _ name: String) {
                guard let v, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent(name))
            }
            write(self?.barView, "gem-bar.png"); write(self?.deskView, "gem-desk.png"); write(apps, "gem-apps.png")
            if let rep = PlatinumMenuController.shared.snapshot(GEMMenus.items("View"), look: .gem, hovered: 4) {
                try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("gem-view-menu.png"))
            }
            if let rep = PlatinumMenuController.shared.snapshot(GEMMenus.items("Desk"), look: .gem, hovered: 4) {
                try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("gem-desk-menu.png"))
            }
            // A window bar as TitleBarOverlayController draws it over another app's window.
            let g = GEMOverlayBar.units * GEMChrome.scale, w: CGFloat = 640
            let bar = NSImage(size: NSSize(width: w, height: g), flipped: true) { r in
                GEMOverlayBar.draw(r, title: "Mail – Inbox", front: true,
                                   buttons: [(.close, NSRect(x: 0, y: 0, width: g, height: g)), (.minimize, NSRect(x: w - 2 * g + GEMChrome.scale, y: 0, width: g, height: g)),
                                             (.maximize, NSRect(x: w - g, y: 0, width: g, height: g))], pressed: { _ in false })
                return true
            }
            if let tiff = bar.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
                try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("gem-window-bar.png"))
            }
            let frame = GEMAppsWindowController.shared.view?.window?.frame ?? .zero
            try? "\(frame)".write(to: dir.appendingPathComponent("gem-apps-frame.txt"), atomically: true, encoding: .utf8)
            GEMAppsWindowController.shared.close()
        }
    }
}

// MARK: - Running apps (Lastenheft: "Laufende Apps erkennen und wieder aufrufen")

/// The installations that run, by their resolved bundle path: an app counts until its last
/// process of that copy ends, hidden or without a window as much as in front.
final class GEMRunning {
    static let shared = GEMRunning()
    static let changed = Notification.Name("GEMRunningChanged")
    private(set) var paths: Set<String> = []
    private var observers: [NSObjectProtocol] = []

    func start() {
        guard observers.isEmpty else { return }
        refresh()
        let ws = NSWorkspace.shared.notificationCenter
        activated(NSWorkspace.shared.frontmostApplication)
        observers = [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification].map {
            ws.addObserver(forName: $0, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        } + [ws.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            self?.activated(note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
        }]
    }

    func stop() { observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver); observers = [] }

    func isRunning(_ url: URL) -> Bool { paths.contains(url.resolvingSymlinksInPath().path) }

    /// Process ids, the last activated first.
    private var order: [pid_t] = []
    private func activated(_ app: NSRunningApplication?) {
        guard let pid = app?.processIdentifier else { return }
        order.removeAll { $0 == pid }; order.insert(pid, at: 0)
    }

    /// The programs the Desk menu lists: regular apps, RetroMac left out, the last used first;
    /// those not seen in front since the theme came on follow, the latest started first.
    func recent(_ apps: [NSRunningApplication] = NSWorkspace.shared.runningApplications) -> [NSRunningApplication] {
        let listed = ApplicationMenuController.listedApps(apps)
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        return listed.sorted { a, b in
            switch (rank[a.processIdentifier], rank[b.processIdentifier]) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return (a.launchDate ?? .distantPast) > (b.launchDate ?? .distantPast)
            }
        }
    }

    private func refresh() {
        let now = Set(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated }
            .compactMap { $0.bundleURL?.resolvingSymlinksInPath().path })
        let changed = now.symmetricDifference(paths)
        paths = now
        if !changed.isEmpty { NotificationCenter.default.post(name: Self.changed, object: changed) }
    }
}

// MARK: - Menu bar (D3, D4)

enum GEMMenus {
    static let titles = ["Desk", "File", "View", "Options"]

    static func items(_ title: String) -> [PlatinumMenuItem] {
        let c = GEMDesktopController.shared
        let apps = GEMAppsWindowController.shared
        let sel = c.selectedURLsAndItems()
        let none = sel.apps.isEmpty && sel.desk.isEmpty
        switch title {
        case "Desk":
            // The running programs after a rule, the last used first; a click brings one forward.
            let running = GEMRunning.shared.recent().map { app in
                PlatinumMenuItem.action("  " + (app.localizedName ?? app.bundleIdentifier ?? "?")) { ApplicationMenuController.bringForward(app) }
            }
            return [.action("Desktop Info...") { GEMDialog.desktopInfo() },
                    .separator(),
                    .action("RetroMac Applications...") { _ = c.openApps() }]
                + (running.isEmpty ? [] : [.separator()] + running)
        case "File":
            return [.action("Open", dimmed: none) { c.openSelection() },
                    .action("Show Info...", dimmed: none) { c.showInfo() },
                    // Into the folder drive A's window shows, the only window here that holds files.
                    .action("New Folder...", dimmed: !GEMFolderWindowController.shared.isVisible) { GEMFolderWindowController.shared.view?.newFolder() },
                    .separator(),
                    // The icons without room on the desktop, by keyboard too (P1).
                    .action("More...", dimmed: c.deskView?.overflow.isEmpty ?? true) { c.deskView?.showOverflow() },
                    .action("Locate Application...") { c.locateApplication() },
                    .separator(),
                    .action("Close Window", dimmed: !apps.isVisible) { apps.close() }]
        case "View":
            // The order and the separators of the Falcon's View menu (`_3.png`).
            let s = GEMAppsSettings.self
            let sort = { (m: GEMAppsSettings.Sort, t: String) in PlatinumMenuItem.action(t, ticked: s.sort == m) { s.sort = m } }
            return [.action("Show as Icons", ticked: !s.asText) { s.asText = false },
                    .action("Show as Text", ticked: s.asText) { s.asText = true },
                    .separator(),
                    sort(.name, "Sort by Name"), sort(.date, "Sort by Date"), sort(.size, "Sort by Size"),
                    sort(.type, "Sort by Type"), sort(.none, "No sort"),
                    .separator(),
                    .action("Size to Fit", ticked: s.sizeToFit) { s.sizeToFit.toggle() },
                    .separator(),
                    .action("Set Color & Style...") { GEMDialog.colorAndStyle() }]
        default:
            let pinned = sel.desk.contains { if case .app = $0.kind { return true }; return $0.kind == .printer }
            return [.action("Install Application...") { c.installApplication() },
                    .action("Remove Desktop Icon", dimmed: !pinned) { c.selectedDesk?.unpinSelected() },
                    .separator(),
                    .action("Desktop Configuration...") { GEMDialog.desktopConfiguration() },
                    .action("Save Desktop") { c.deskView?.save() },
                    .separator(),
                    .action("Set Video...") { GEMDialog.setVideo() }]
        }
    }
}

final class GEMMenuBarView: GEMView {
    private(set) var openTitle: Int? { didSet { needsDisplay = true } }
    /// The front app's real menus, drawn after Desk in place of File, View and Options; nil while the desktop is in front.
    var appMenus: [RealMenu]? { didSet { needsDisplay = true } }
    /// The real menu bar slot whose menu is open, drawn inverted.
    var realOpen: Int? { didSet { if realOpen != oldValue { needsDisplay = true } } }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Each title a space either side, from 16 in: " Desk " covers 16 … 63 in `_2.png`.
    static func titleRect(_ i: Int) -> NSRect {
        var x: CGFloat = 16
        for t in GEMMenus.titles.prefix(i) { x += GEMChrome.textWidth(" \(t) ") }
        return NSRect(x: x, y: 0, width: GEMChrome.textWidth(" \(GEMMenus.titles[i]) "), height: GEMChrome.barHeight - 1)
    }

    /// Over another app, in units at `scale` points each: Desk in the Apple menu's place, from the
    /// left edge up to the app's first title (never wider than on the desktop), then each of the
    /// app's titles exactly where the real one is, so its menu drops under it. The real places win.
    static func appRects(_ menus: [RealMenu], scale: CGFloat) -> [NSRect] {
        let h = GEMChrome.barHeight - 1
        let titles = menus.map { NSRect(x: $0.frame.minX / scale, y: 0, width: $0.frame.width / scale, height: h) }
        let desk = NSRect(x: 0, y: 0, width: max(0, min(titles.first?.minX ?? .infinity, titleRect(0).maxX)), height: h)
        return [desk] + titles
    }

    var titles: [String] { appMenus.map { [GEMMenus.titles[0]] + $0.map(\.title) } ?? GEMMenus.titles }
    func rect(_ i: Int) -> NSRect { appMenus.map { Self.appRects($0, scale: GEMChrome.scale)[i] } ?? Self.titleRect(i) }
    func titleIndex(at p: NSPoint) -> Int? { titles.indices.first { rect($0).contains(p) } }
    /// The black rule: the bar's last row, however tall the Mac's menu bar made it.
    private var rule: CGFloat { max(GEMChrome.barHeight, bounds.height) - 1 }

    override func draw(_ dirtyRect: NSRect) {
        GEMChrome.fillDesk(bounds)
        NSColor.white.setFill(); NSRect(x: 0, y: 0, width: bounds.width, height: rule).fill()
        NSColor.black.setFill(); NSRect(x: 0, y: rule, width: bounds.width, height: 1).fill()
        let textY = ((rule - GEMChrome.rowH) / 2).rounded(.down)
        if let appMenus {
            // The 8 × 16 font at one point a pixel, the half resolution's size, so a title fits the real one's width.
            let s = GEMChrome.scale, f = 1 / s
            for (i, r) in Self.appRects(appMenus, scale: s).enumerated() {
                let t = titles[i]
                let open = i == 0 ? openTitle == 0 : realOpen == appMenus[i - 1].slot
                if open { NSColor.black.setFill(); NSRect(x: r.minX + 1, y: 1, width: r.width - 2, height: rule - 1).fill() }
                let w = GEMChrome.textWidth(t) * f
                let x = ((w <= r.width ? r.minX + (r.width - w) / 2 : r.minX) * s).rounded() / s
                let y = ((rule - GEMChrome.rowH * f) / 2 * s).rounded(.down) / s
                NSGraphicsContext.saveGraphicsState()
                NSRect(x: r.minX, y: 0, width: r.width, height: rule).clip()   // a long title does not run into the next
                let m = NSAffineTransform(); m.translateX(by: x, yBy: y); m.scale(by: f); m.concat()
                GEMChrome.text(t, at: .zero, color: open ? .white : .black)
                NSGraphicsContext.restoreGraphicsState()
            }
            return
        }
        for (i, t) in GEMMenus.titles.enumerated() {
            let r = Self.titleRect(i)
            let open = openTitle == i
            if open { NSColor.black.setFill(); NSRect(x: r.minX + 1, y: 1, width: r.width - 2, height: rule - 1).fill() }
            GEMChrome.text(t, at: NSPoint(x: r.minX + GEMChrome.charW, y: textY), color: open ? .white : .black)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    /// GEM opens a menu as the pointer reaches its title, and moves to the next title with it.
    /// Another app's titles open on a click only, as their menus are the Mac's.
    override func mouseMoved(with event: NSEvent) {
        if let i = titleIndex(at: convert(event.locationInWindow, from: nil)), appMenus == nil || i == 0 { open(i) }
    }
    override func mouseDown(with event: NSEvent) {
        if let i = titleIndex(at: convert(event.locationInWindow, from: nil)) { open(i) } else { PlatinumMenuController.shared.dismissAll() }
    }

    func open(_ i: Int) {
        guard openTitle != i, let window else { return }
        let menus = PlatinumMenuController.shared
        if let appMenus, i > 0 {
            if menus.isOpen { menus.dismissAll() }
            GEMDesktopController.shared.press(appMenus[i - 1])
            return
        }
        let r = rect(i)
        // The pulldown's top line lies on the bar's rule, its left edge one unit left of the title.
        let anchor = window.convertToScreen(convert(NSRect(x: r.minX - 1, y: 0, width: r.width, height: rule + 1), to: nil))
        menus.ignoreClickWindow = window
        menus.show(GEMMenus.items(titles[i]), below: anchor.offsetBy(dx: 0, dy: GEMChrome.scale), look: .gem)
        openTitle = i
        menus.onDismiss = { [weak self] in self?.openTitle = nil }
    }

    /// VoiceOver: the titles, each opening its menu.
    private var axParts: [AccessibleHotspot] = []
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .menuBar }
    override func accessibilityChildren() -> [Any]? {
        let titles = titles
        axParts = titles.indices.map { i in
            AccessibleHotspot.make(in: self, label: titles[i], rect: rect(i), role: .menuBarItem) { [weak self] in self?.open(i) }
        }
        return axParts
    }
}

// MARK: - Desktop (D1, D2)

final class GEMDesktopView: GEMView {
    enum Kind: Equatable { case floppy, boot(URL), apps, trash, volume(URL), app(URL), printer, more }
    struct Item {
        let id: String; let name: String; let kind: Kind; let letter: Character?
        /// A pin whose disk is away: drawn dimmed, not startable (P2b).
        var missing = false
        var isApp: Bool { if case .app = kind { return true }; return false }
        var appURL: URL? { if case .app(let u) = kind { return u }; return nil }
    }

    /// The bar's height in units; the first row starts a little under it.
    var top: CGFloat = GEMChrome.barHeight
    /// Another screen's desktop, by its display UUID: APPS and the apps pinned there, their places kept per display (P2a).
    var displayID: String?
    static let margin: CGFloat = 4
    private(set) var items: [Item] = []
    private var cells: [String: (c: Int, r: Int)] = [:]
    /// Pins that found no cell: the More icon offers them.
    private(set) var overflow: [Item] = []
    /// The selected icons' ids; `GEMDesktopController` keeps them on one screen's desktop at a time.
    var selection: Set<String> = [] { didSet { needsDisplay = true } }
    private var custom = DesktopStore.ThemeCustom()
    private var themeKey: String { ThemeManager.shared.activeTheme?.config.settingsKey ?? "gem" }
    private var images: [String: NSImage] = [:]

    private var dragStart: NSPoint?, dragOffset: NSSize?
    private var bandStart: NSPoint?, band: NSRect?
    private var dropTarget: String? { didSet { if dropTarget != oldValue { needsDisplay = true } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    var selectedItems: [Item] { items.filter { selection.contains($0.id) } }

    // MARK: Model

    /// Columns of at least a cell's width, spread over the whole width, so the left column sits at
    /// the left edge and the pins' at the right one (P1: the desktop fills the usable area).
    var columns: Int { max(1, Int(bounds.width / GEMChrome.cellW)) }
    var columnW: CGFloat { (bounds.width / CGFloat(columns)).rounded(.down) }
    var rows: Int { max(2, Int((bounds.height - top - 2 * Self.margin) / GEMChrome.cellH)) }

    /// The floppy (A), SYSTEM (C) and APPS (D), then the mounted volumes, TRASH, and the apps the user pinned; on
    /// another screen's desktop (`displayID` set) APPS and the apps pinned on that screen.
    func reload() {
        custom = DesktopStore.load(theme: themeKey)
        var list = [Item(id: "apps", name: "APPS", kind: .apps, letter: "D")]
        if displayID == nil {
            list.insert(Item(id: "boot", name: "SYSTEM", kind: .boot(URL(fileURLWithPath: "/")), letter: "C"), at: 0)
            if FloppyDrive.isAvailable { list.insert(Item(id: "floppy", name: "FLOPPY DISK", kind: .floppy, letter: "A"), at: 0) }
            let letters = Array("EFGHIJKLMNOPQRSTUVWXYZ")
            for (n, v) in DesktopIconsController.mountedVolumes().enumerated() {
                list.append(Item(id: "vol:" + v.path, name: v.lastPathComponent, kind: .volume(v), letter: n < letters.count ? letters[n] : nil))
            }
            list.append(Item(id: "trash", name: "TRASH", kind: .trash, letter: nil))
            // The Printer of Complete the look, once, on the main screen's desktop (document 60).
            if DesktopIconsController.printerOn(custom, config: ThemeManager.shared.activeTheme?.config) { list.append(Item(id: "printer", name: "PRINTER", kind: .printer, letter: nil)) }
        }
        list += Self.pins(custom.added, display: displayID)
        let placed = Self.layout(list.map(\.id), saved: Self.positions(custom.positions, display: displayID), columns: columns, rows: rows)
        cells = placed.cells
        overflow = list.filter { placed.overflow.contains($0.id) }
        items = list.filter { cells[$0.id] != nil }
        if cells["more"] != nil { items.append(Item(id: "more", name: "More…", kind: .more, letter: nil)) }
        selection = selection.filter { id in items.contains { $0.id == id } }
        needsDisplay = true
    }

    /// Where every icon goes: its saved cell if that is on screen and free; the drives down the
    /// left from the top, TRASH in the bottom left corner, pinned apps down the right edge. When
    /// the cells run out, the last pins, then the last volumes, give way to a More icon that lists
    /// them (P1): no icon covers another, SYSTEM, APPS and TRASH always keep a cell, and every
    /// volume stays reachable, on the desktop or through More.
    static func layout(_ ids: [String], saved: [String: [CGFloat]], columns: Int, rows: Int) -> (cells: [String: (c: Int, r: Int)], overflow: [String]) {
        var out: [String: (c: Int, r: Int)] = [:]
        var taken = Set<Int>()
        func key(_ c: Int, _ r: Int) -> Int { c * 10_000 + r }
        func place(_ id: String, _ c: Int, _ r: Int) { out[id] = (c, r); taken.insert(key(c, r)) }
        let isPin = { (id: String) in id.hasPrefix("app:") }
        for id in ids {
            if let p = saved[id], p.count == 2, Int(p[0]) < columns, Int(p[1]) < rows, Int(p[0]) >= 0, Int(p[1]) >= 0,
               !taken.contains(key(Int(p[0]), Int(p[1]))) { place(id, Int(p[0]), Int(p[1])) }
        }
        func free(fromRight: Bool) -> (Int, Int)? {
            for c in (fromRight ? Array((0..<columns).reversed()) : Array(0..<columns)) {
                for r in 0..<rows where !taken.contains(key(c, r)) { return (c, r) }
            }
            return nil
        }
        if out["trash"] == nil, ids.contains("trash") {
            if !taken.contains(key(0, rows - 1)) { place("trash", 0, rows - 1) } else if let f = free(fromRight: false) { place("trash", f.0, f.1) }
        }
        var homeless: [String] = []
        for id in ids where out[id] == nil {
            if let f = free(fromRight: isPin(id)) { place(id, f.0, f.1) } else { homeless.append(id) }
        }
        var overflow = homeless.filter(isPin)
        let essential: Set<String> = ["floppy", "boot", "apps", "trash"]
        /// The last pin placed gives its cell up; with `volumes`, the last volume when no pin is left.
        func evict(volumes: Bool) -> (c: Int, r: Int)? {
            guard let id = ids.last(where: { isPin($0) && out[$0] != nil })
                    ?? (volumes ? ids.last(where: { $0.hasPrefix("vol:") && out[$0] != nil }) : nil),
                  let cell = out[id] else { return nil }
            out[id] = nil; overflow.append(id)
            return cell
        }
        for id in homeless where !isPin(id) {
            if let cell = evict(volumes: essential.contains(id)) { out[id] = cell } else { overflow.append(id) }
        }
        if !overflow.isEmpty {
            if let f = free(fromRight: true) { place("more", f.0, f.1) } else if let cell = evict(volumes: true) { out["more"] = cell }
        }
        let order = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
        return (out, overflow.sorted { order[$0, default: 0] < order[$1, default: 0] })
    }

    /// The apps pinned on one screen's desktop. A pin on a disk that is away stays, dimmed (P2b);
    /// one deleted from a disk that is here goes.
    static func pins(_ added: [DockThemeConfig.DesktopIconEntry], display: String?) -> [Item] {
        added.compactMap { e in
            guard e.type == "app", e.display == display, let path = e.path else { return nil }
            let away = !FileManager.default.fileExists(atPath: path)
            guard !away || onAbsentVolume(path) else { return nil }
            return Item(id: "app:" + path, name: e.name, kind: .app(URL(fileURLWithPath: path)), letter: nil, missing: away)
        }
    }

    /// The apps among `urls` pinned on one screen's desktop, each once there, at `cell` when one is given.
    static func pinning(_ urls: [URL], display: String?, at cell: (c: Int, r: Int)?, in custom: inout DesktopStore.ThemeCustom) {
        for url in urls where url.pathExtension == "app" {
            let path = url.path
            guard !custom.added.contains(where: { $0.path == path && $0.display == display }) else { continue }
            let name = FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: "")
            var e = DockThemeConfig.DesktopIconEntry(name: name, icon: "", type: "app")
            e.path = path; e.display = display
            custom.added.append(e)
            if let cell { custom.positions[key("app:" + path, display: display)] = [CGFloat(cell.c), CGFloat(cell.r)] }
        }
    }

    /// Remove Desktop Icon on one screen's desktop: the pins and their places there go, the apps stay (D2).
    static func unpinning(_ paths: Set<String>, display: String?, in custom: inout DesktopStore.ThemeCustom) {
        custom.added.removeAll { $0.display == display && paths.contains($0.path ?? "") }
        for p in paths { custom.positions[key("app:" + p, display: display)] = nil }
    }

    /// The stored key of an icon's place: its id on the main desktop, "<id>@<display UUID>" on another screen's.
    static func key(_ id: String, display: String?) -> String { display.map { id + "@" + $0 } ?? id }

    func save() {
        custom = DesktopStore.load(theme: themeKey)   // the other screens' desktops keep their places in it too
        custom.positions = Self.storing(cells, in: custom.positions, display: displayID)
        DesktopStore.save(custom, theme: themeKey)
    }

    /// A pin's path on a disk that is not mounted: /Volumes/<name>/… with no /Volumes/<name>.
    static func onAbsentVolume(_ path: String) -> Bool {
        let parts = path.split(separator: "/")
        guard parts.count > 2, parts[0] == "Volumes" else { return false }
        return !FileManager.default.fileExists(atPath: "/Volumes/" + parts[1])
    }

    /// The saved places of one screen's desktop: the main one's under the icon's id, another
    /// screen's under "<id>@<display UUID>". The main desktop's ids never match another's keys.
    static func positions(_ stored: [String: [CGFloat]], display: String?) -> [String: [CGFloat]] {
        guard let display else { return stored.filter { !$0.key.hasPrefix("apps@") } }
        return Dictionary(uniqueKeysWithValues: stored.compactMap { k, v in k.hasSuffix("@" + display) ? (String(k.dropLast(display.count + 1)), v) : nil })
    }

    /// The cells written over the stored places; an icon without a cell now (a pin in More or on
    /// a disk that is away, a volume ejected, another screen's APPS) keeps the place it had.
    static func storing(_ cells: [String: (c: Int, r: Int)], in stored: [String: [CGFloat]], display: String?) -> [String: [CGFloat]] {
        var out = stored
        for (id, cell) in cells where id != "more" { out[key(id, display: display)] = [CGFloat(cell.c), CGFloat(cell.r)] }
        return out
    }

    func pin(_ urls: [URL], near cell: (c: Int, r: Int)?) {
        custom = DesktopStore.load(theme: themeKey)   // another screen's desktop may have pinned since
        let free = cell.flatMap { c in cells.values.contains { $0 == c } ? nil : c }
        Self.pinning(urls, display: displayID, at: free, in: &custom)
        DesktopStore.save(custom, theme: themeKey)
        reload()
    }

    /// Remove Desktop Icon: only the icon goes; the app stays where it is (D2).
    func unpinSelected() {
        let paths = Set(selectedItems.compactMap { $0.appURL?.path })
        let printer = selectedItems.contains { $0.kind == .printer }
        guard !paths.isEmpty || printer else { return }
        custom = DesktopStore.load(theme: themeKey)
        Self.unpinning(paths, display: displayID, in: &custom)
        if printer { custom.printer = false }   // only the icon goes; Complete the look offers it again
        DesktopStore.save(custom, theme: themeKey)
        reload()
        save()
    }

    func open(_ item: Item) {
        switch item.kind {
        case .boot(let u), .volume(let u): NSWorkspace.shared.open(u)
        case .floppy: GEMFloppy.open(on: window?.screen)
        case .apps: GEMAppsWindowController.shared.show(on: window?.screen)
        case .trash: NSWorkspace.shared.open(CDEActions.trash)
        case .printer: DotMatrixWindow.show()
        case .app(let u): GEMApps.open(GEMApp(url: u, name: item.name, bundleID: Bundle(url: u)?.bundleIdentifier, category: "", missing: item.missing))
        case .more: showOverflow()
        }
    }

    /// The pins without a cell, as a GEM menu at the More icon; the keyboard reaches it too.
    func showOverflow() {
        guard let l = layout(for: "more"), let window else { return }
        let anchor = window.convertToScreen(convert(l.frame, to: nil))
        PlatinumMenuController.shared.show(overflow.map { item in .action(item.name) { [weak self] in self?.open(item) } }, below: anchor, look: .gem)
    }

    // MARK: Geometry

    func cellRect(_ c: Int, _ r: Int) -> NSRect {
        NSRect(x: CGFloat(c) * columnW, y: top + Self.margin + CGFloat(r) * GEMChrome.cellH, width: columnW, height: GEMChrome.cellH)
    }
    func layout(for id: String) -> GEMChrome.IconLayout? {
        guard let cell = cells[id], let item = items.first(where: { $0.id == id }) else { return nil }
        return GEMChrome.iconLayout(cell: cellRect(cell.c, cell.r), name: item.name, isApp: item.isApp)
    }
    private func hit(_ p: NSPoint) -> Item? { items.last { layout(for: $0.id)?.contains(p) ?? false } }
    private func cell(at p: NSPoint) -> (c: Int, r: Int) {
        (min(columns - 1, max(0, Int(p.x / columnW))), min(rows - 1, max(0, Int((p.y - top - Self.margin) / GEMChrome.cellH))))
    }

    func redraw(_ id: String) { if let l = layout(for: id) { setNeedsDisplay(l.frame.insetBy(dx: -1, dy: -1)) } }

    /// Only the pins whose app started or ended repaint.
    func runningChanged(_ paths: Set<String>) {
        for item in items { if let u = item.appURL, paths.contains(u.resolvingSymlinksInPath().path) { redraw(item.id) } }
    }

    // MARK: Drawing

    private func image(_ file: String) -> NSImage? {
        if let i = images[file] { return i }
        let i = ThemeManager.shared.activeTheme?.iconResource(file).flatMap { NSImage(contentsOf: $0) }
        images[file] = i
        return i
    }

    /// The picture of an item, in its selected form: the originals' second bitmaps from
    /// DESKICON.RSC, the app motifs' own selected state.
    func picture(_ item: Item, selected: Bool) -> NSImage? {
        let s = selected ? "_sel" : ""
        switch item.kind {
        case .boot, .volume, .apps: return image("drive\(s).png")
        case .floppy: return image("floppy\(s).png")
        case .printer: return image("printer\(s).png")
        case .trash: return image((GEMDesktopController.shared.trashFull ? "trash-full" : "trash-empty") + "\(s).png")
        case .app(let u): return GEMApps.icon(bundleID: Bundle(url: u)?.bundleIdentifier, selected: selected)
        case .more: return image("folder\(s).png")
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        GEMChrome.fillDesk(dirtyRect)
        NSGraphicsContext.current?.imageInterpolation = .none
        for item in items {
            guard let l = layout(for: item.id), l.frame.intersects(dirtyRect) else { continue }
            let sel = selection.contains(item.id) || dropTarget == item.id
            GEMChrome.drawIcon(picture(item, selected: sel), letter: item.letter, layout: l, selected: sel,
                               running: !item.missing && (item.appURL.map(GEMRunning.shared.isRunning) ?? false), dimmed: item.missing)
        }
        // The outlines GEM drags across the desktop, and the rubber band.
        if let off = dragOffset {
            for item in selectedItems {
                guard let l = layout(for: item.id) else { continue }
                GEMChrome.outline(l.icon.offsetBy(dx: off.width, dy: off.height))
                GEMChrome.outline(l.block.offsetBy(dx: off.width, dy: off.height))
            }
        }
        if let band { GEMChrome.outline(band) }
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        GEMDesktopController.shared.desktopClicked()
        GEMDesktopController.shared.deskClicked(self)
        let p = convert(event.locationInWindow, from: nil)
        let shift = event.modifierFlags.contains(.shift)
        if let item = hit(p) {
            if event.clickCount == 2 { open(item); return }
            if shift { if selection.contains(item.id) { selection.remove(item.id) } else { selection.insert(item.id) } }
            else if !selection.contains(item.id) { selection = [item.id] }
            dragStart = p
        } else {
            if !shift { selection = [] }
            bandStart = p
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let s = dragStart, !selection.isEmpty {
            if dragOffset != nil || hypot(p.x - s.x, p.y - s.y) > 2 { dragOffset = NSSize(width: p.x - s.x, height: p.y - s.y) }
            dropTarget = hit(p).flatMap { $0.kind == .trash && !selection.contains($0.id) ? $0.id : nil }
            needsDisplay = true
        } else if let s = bandStart {
            let r = NSRect(x: min(s.x, p.x), y: min(s.y, p.y), width: abs(p.x - s.x), height: abs(p.y - s.y))
            band = r
            selection = Set(items.filter { layout(for: $0.id)?.intersects(r) ?? false }.map(\.id))
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer { dragStart = nil; dragOffset = nil; bandStart = nil; band = nil; dropTarget = nil; needsDisplay = true }
        guard let off = dragOffset else { return }
        let p = convert(event.locationInWindow, from: nil)
        if let target = hit(p), target.kind == .trash, !selection.contains(target.id) {
            // Icons dropped on TRASH: a pinned app loses its icon only; drives are not thrown away.
            unpinSelected()
            return
        }
        let dc = Int((off.width / columnW).rounded()), dr = Int((off.height / GEMChrome.cellH).rounded())
        guard dc != 0 || dr != 0 else { return }
        let moving = selection
        let others = Set(cells.filter { !moving.contains($0.key) }.values.map { $0.c * 10_000 + $0.r })
        for id in moving {
            guard let old = cells[id] else { continue }
            let n = (c: min(columns - 1, max(0, old.c + dc)), r: min(rows - 1, max(0, old.r + dr)))
            if !others.contains(n.c * 10_000 + n.r) { cells[id] = n }
        }
        save()
    }

    // MARK: Drops from the Finder and from APPS

    private func fileURLs(_ info: NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }
    override func draggingEntered(_ info: NSDraggingInfo) -> NSDragOperation { draggingUpdated(info) }
    override func draggingUpdated(_ info: NSDraggingInfo) -> NSDragOperation {
        let p = convert(info.draggingLocation, from: nil)
        if let t = hit(p), t.kind == .trash {
            // APPS lists the installed apps, it holds no files of its own: an app dragged out of
            // it onto TRASH would throw the real program away (Lastenheft §5: the catalogue
            // never changes app bundles). Finder drops still go to the trash.
            guard !(info.draggingSource is GEMAppsView) else { dropTarget = nil; return [] }
            dropTarget = t.id; return .delete
        }
        // Files onto drive A are copied onto the disk in it.
        if let t = hit(p), t.kind == .floppy, FloppyDrive.shared.inserted != nil, !fileURLs(info).isEmpty,
           !(info.draggingSource is GEMAppsView), !(info.draggingSource is GEMFolderView) { dropTarget = t.id; return .copy }
        dropTarget = nil
        return fileURLs(info).contains { $0.pathExtension == "app" } && hit(p) == nil ? .link : []
    }
    override func draggingExited(_ info: NSDraggingInfo?) { dropTarget = nil }
    override func performDragOperation(_ info: NSDraggingInfo) -> Bool {
        let p = convert(info.draggingLocation, from: nil)
        let urls = fileURLs(info)
        dropTarget = nil
        guard !urls.isEmpty else { return false }
        if let t = hit(p), t.kind == .floppy {
            guard FloppyDrive.shared.inserted != nil, !(info.draggingSource is GEMAppsView), !(info.draggingSource is GEMFolderView) else { return false }
            GEMFloppy.copy(urls)
            return true
        }
        if let t = hit(p), t.kind == .trash {
            guard !(info.draggingSource is GEMAppsView) else { return false }
            // Into the Mac's own trash, where it can be put back from; TOS asked first, so does this.
            let what = urls.count == 1 ? "\"\(urls[0].lastPathComponent)\"" : "\(urls.count) items"
            GEMDialog.show([.text("Move \(what)"), .text("to the Trash?")], buttons: ["OK", "Cancel"]) { choice in
                guard choice == 0 else { return }
                NSWorkspace.shared.recycle(urls) { _, error in
                    if error != nil { DispatchQueue.main.async { GEMDialog.show([.text("The items could not"), .text("be moved to the Trash.")], buttons: ["OK"]) } }
                }
            }
            return true
        }
        pin(urls, near: cell(at: p))
        return true
    }

    // MARK: VoiceOver

    private var axParts: [AccessibleHotspot] = []
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityChildren() -> [Any]? {
        axParts = items.compactMap { item in
            guard let l = layout(for: item.id) else { return nil }
            var name = item.kind == .floppy ? "Floppy disk, drive A" : item.kind == .apps ? "APPS, all applications" : item.kind == .more ? "More, \(overflow.count) more icons" : item.name
            if item.missing { name += ", not reachable" } else if let u = item.appURL, GEMRunning.shared.isRunning(u) { name += ", running" }
            return AccessibleHotspot.make(in: self, label: name, rect: l.frame) { [weak self] in self?.open(item) }
        }
        return axParts
    }
}
