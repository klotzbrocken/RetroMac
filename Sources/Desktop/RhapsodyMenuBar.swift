import AppKit
import ApplicationServices

/// Rhapsody DR2's menu bar (desktop-16x10-*.png): the coloured apple, the menus and the front
/// program's icon and name at the right end, over the Mac's menu bar. While the desktop is in
/// front (the Finder with no window of its own in front, or RetroMac's Applications window) it
/// carries the Workspace Manager's File, Edit, View, Tools, Window, Services and Help; any other
/// app's menus are read through Accessibility and drawn in Rhapsody's style over the real ones,
/// and a click presses the real title so the app's own menu drops beneath. The apple opens DR2's
/// own Apple menu; with Option held, the Mac's real one (Restart, Shut Down, Force Quit). Without
/// Accessibility, or for an app without menus, the bar steps aside.
final class RhapsodyMenuBarController {
    static let shared = RhapsodyMenuBarController()
    private var bar: NSPanel?
    private var observers: [NSObjectProtocol] = []
    /// The front app's real menus, read and pressed through Accessibility.
    private let mirror = RealMenuMirror("rhapsody")
    /// ⌘O and ⌘W while the Workspace has the keyboard; a click into another app.
    private var keyMonitor: Any?
    private var clickMonitor: Any?
    /// The app in front when the desktop was last clicked: until a click goes into another app's
    /// window or another app comes to the front, the Workspace keeps the bar. The Finder, brought
    /// forward by that click, keeps its windows on screen and would otherwise take the bar with them.
    private var heldFor: pid_t?
    /// Workspace menus torn off the bar, open until closed.
    private var tornOff: [RhapsodyTornOffMenu] = []

    func update() {
        guard AppSettings.shared.dockEnabled, !AppSettings.shared.dockOnly, RetroFrameTheme.isRhapsody else { hide(); return }
        show()
    }

    func hide() {
        observers.forEach(NotificationCenter.default.removeObserver); observers = []
        mirror.stop()
        [keyMonitor, clickMonitor].compactMap { $0 }.forEach(NSEvent.removeMonitor); keyMonitor = nil; clickMonitor = nil
        heldFor = nil
        tornOff.forEach { $0.orderOut(nil) }; tornOff = []
        if bar?.isVisible == true, PlatinumMenuController.shared.isOpen { PlatinumMenuController.shared.dismissAll() }
        bar?.orderOut(nil); bar = nil
    }

    var barView: RhapsodyMenuBarView? { bar?.contentView as? RhapsodyMenuBarView }

    private func show() {
        if bar == nil {
            let b = TopEdgePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            b.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)   // over the Mac's menu bar and its apple
            b.isOpaque = true; b.hasShadow = false; b.hidesOnDeactivate = false
            b.acceptsMouseMovedEvents = true
            b.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            b.title = "Menu Bar"   // what VoiceOver calls it
            b.contentView = RhapsodyMenuBarView(frame: .zero)
            bar = b
            observers = [
                NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.layout() },
            ]
            mirror.openChanged = { [weak self] slot in self?.barView?.realOpen = slot }
            mirror.start { [weak self] in self?.followFront() }
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in self?.keyEquivalent(e) == true ? nil : e }
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.heldFor = nil }
        }
        layout()
        followFront()
    }

    private func layout() {
        guard let screen = NSScreen.screens.first else { return }
        let h = max(22, screen.frame.maxY - screen.visibleFrame.maxY)
        bar?.setFrame(NSRect(x: screen.frame.minX, y: screen.frame.maxY - h, width: screen.frame.width, height: h), display: true)
    }

    /// The Workspace has the focus: the Finder with none of its windows in front, RetroMac with no
    /// window or with the Applications catalogue key, or right after a click on a desktop icon.
    /// Any other app gets its own menus in the bar; RetroMac's other windows and a full-screen
    /// Space get the Mac's bar.
    func followFront() {
        guard bar != nil else { return }
        if workspaceHeld() { return showWorkspace() }
        let key = NSApp.keyWindow
        mirror.follow(ownDesktopKey: key == nil || key === AppFolderController.shared.window || key === bar) { [weak self] shown in
            switch shown {
            case .desktop: self?.showWorkspace()
            case .menus(let menus): if self?.workspaceHeld() == false { self?.barView?.appMenus = menus; self?.setBar(true) }
            case .macBar: self?.setBar(false)
            }
        }
    }

    private func showWorkspace() {
        barView?.appMenus = nil; setBar(true)
        tornOff.forEach { $0.reload() }   // what the selection allows may have changed
    }

    /// A click on the desktop (`window`: the icon layer, when an icon was clicked) gives the
    /// Workspace the bar, and with an icon the keyboard: ⌘O opens it, ⌘W closes Applications.
    func desktopClicked(in window: NSWindow? = nil) {
        guard bar != nil else { return }
        heldFor = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? getpid()
        window?.makeKey()
        showWorkspace()
    }

    private func workspaceHeld() -> Bool {
        let front = NSWorkspace.shared.frontmostApplication
        if !Self.holdsWorkspace(heldFor: heldFor, front: front?.processIdentifier, own: getpid(),
                                frontIsFinder: front?.bundleIdentifier == "com.apple.finder") { heldFor = nil }
        return heldFor != nil
    }

    /// Whether a desktop click still holds the bar: the app in front is the one that was then,
    /// RetroMac, or the Finder (which the click on the free desktop brings forward).
    static func holdsWorkspace(heldFor: pid_t?, front: pid_t?, own: pid_t, frontIsFinder: Bool) -> Bool {
        guard let heldFor else { return false }
        guard let front else { return true }
        return front == heldFor || front == own || frontIsFinder
    }

    /// The Workspace's key equivalents, while one of its windows (the icons, Applications) has the
    /// keyboard: the menu row that shows the key runs, as a click on it would.
    private func keyEquivalent(_ e: NSEvent) -> Bool {
        guard e.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
              let key = NSApp.keyWindow, key === AppFolderController.shared.window || key is DesktopIconsPanel,
              let c = e.charactersIgnoringModifiers, let row = RhapsodyMenus.row(forKey: c) else { return false }
        if !row.dimmed, case .action(let run) = row.kind { run() }
        return true
    }

    /// The Workspace menu `title` torn off the bar, its top left at `point` (screen coordinates).
    func tearOff(_ title: String, at point: NSPoint) {
        let menu = RhapsodyTornOffMenu(title: title)
        menu.onClose = { [weak self, weak menu] in self?.tornOff.removeAll { $0 === menu } }
        menu.setFrameTopLeftPoint(point)
        if let vf = (NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main)?.visibleFrame {   // all of it on that screen
            menu.setFrameOrigin(NSPoint(x: min(max(menu.frame.minX, vf.minX), vf.maxX - menu.frame.width),
                                        y: min(max(menu.frame.minY, vf.minY), vf.maxY - menu.frame.height)))
        }
        menu.orderFrontRegardless()
        tornOff.append(menu)
    }

    // MARK: - The real menus

    /// An Option-click on the apple: the real Apple menu, the first title of the front app's menu bar. RetroMac
    /// has no menu bar of its own (it is an agent), so while it is in front the Finder's serves.
    func pressApple() {
        guard AXIsProcessTrusted() else { return }
        var app = NSWorkspace.shared.frontmostApplication
        if app == nil || app?.processIdentifier == getpid() { app = NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == "com.apple.finder" } }
        guard let pid = app?.processIdentifier else { return }
        mirror.press(pid: pid, slot: 0, element: nil)
    }

    /// A click on one of the front app's titles: its real menu opens under ours.
    func press(_ menu: RealMenu) {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
        mirror.press(pid: pid, slot: menu.slot, element: menu.element)
    }

    private func setBar(_ up: Bool) {
        guard let bar else { return }
        if up { bar.orderFrontRegardless(); barView?.needsDisplay = true } else {
            if bar.isVisible, PlatinumMenuController.shared.isOpen { PlatinumMenuController.shared.dismissAll() }
            bar.orderOut(nil)
        }
    }
}

/// Rhapsody's name for the shared `RealMenu`.
typealias RhapsodyRealMenu = RealMenu

/// The Workspace Manager's menus. File and Edit act on what is selected (⌘O, ⌘W), View sets
/// Applications' icons or browser columns and its shelf, Window the theme's own windows, Help the theme's Read Me. Tools and Services carry
/// only what DR2's screenshots show elsewhere (Show Processes); no other title is made up.
enum RhapsodyMenus {
    static let titles = ["File", "Edit", "View", "Tools", "Window", "Services", "Help"]

    static func items(_ title: String) -> [PlatinumMenuItem] {
        let icons = DesktopIconsController.shared
        let catalogue = AppFolderController.shared
        let selected = icons.selectedEntry
        // With Applications in front, Open opens what is selected there.
        let catalogueKey = catalogue.window?.isKeyWindow == true
        switch title {
        case "File":
            return [.action("Open", dimmed: selected == nil && !catalogueKey, shortcut: "⌘O") {
                        // Asked again when chosen: a torn-off File menu keeps its rows a while.
                        if catalogue.window?.isKeyWindow == true { catalogue.openSelection() } else { icons.openSelected() } },
                    .action("Open Applications") { catalogue.show() },
                    .separator(),
                    .action("Close Window", dimmed: !catalogue.isVisible, shortcut: "⌘W") { catalogue.close() }]
        case "Edit":
            return ["Undo", "Cut", "Copy", "Paste"].map { PlatinumMenuItem.action($0, dimmed: true) {} }
                + [.separator(), .action("Select All", dimmed: true) {}]
        case "View":
            // Applications' two views and its shelf; nothing to set while it is closed.
            let columns = AppFolderController.rhapsodyColumns, open = catalogue.isVisible
            return [.action("Icons", ticked: !columns, dimmed: !open) { catalogue.setRhapsodyColumns(false) },
                    .action("Columns", ticked: columns, dimmed: !open) { catalogue.setRhapsodyColumns(true) },
                    .separator(),
                    .action("Shelf", ticked: AppFolderController.rhapsodyShelfShown, dimmed: !open) { catalogue.toggleRhapsodyShelf() }]
        case "Tools":
            return [.action("Processes") { RhapsodyMenus.showProcesses() }]
        case "Window":
            // DR2's Miniaturize Window rolls the File Viewer up to its title strip in place, and
            // ⌘M on the rolled-up viewer brings it back (document 55a).
            return [.action("Applications", ticked: catalogue.isVisible) { catalogue.show() },
                    .separator(),
                    .action("Miniaturize Window", dimmed: !catalogue.isVisible, shortcut: "⌘M") { catalogue.toggleCollapse() },
                    .action("Close Window", dimmed: !catalogue.isVisible) { catalogue.close() }]
        case "Services":
            return [.action("No Services Apply", dimmed: true) {}]
        default:
            return [.action("Rhapsody Help") { ThemeReadmeController.shared.showForActiveTheme() }]
        }
    }

    /// The row whose key equivalent is ⌘`key`, in any of the Workspace's menus.
    static func row(forKey key: String) -> PlatinumMenuItem? {
        let shortcut = "⌘" + key.uppercased()
        return titles.lazy.flatMap { items($0) }.first { $0.shortcut == shortcut }
    }

    /// A Workspace menu dragged off and let go clear of the bar and of the menu (16 pt round it)
    /// is torn off; let go on the bar or near the menu it stays a menu.
    static func tearsOff(at p: NSPoint, menu: NSRect, bar: NSRect) -> Bool {
        !bar.contains(p) && !menu.insetBy(dx: -16, dy: -16).contains(p)
    }

    /// DR2's process list, on the Mac: Activity Monitor.
    static func showProcesses() {
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"), configuration: .init())
    }
}

final class RhapsodyMenuBarView: NSView {
    /// The open Workspace title: an index into `RhapsodyMenus.titles`, or `appMenu`.
    private(set) var openTitle: Int? { didSet { needsDisplay = true } }
    static let appMenu = -1, apple = -2
    /// The front app's real menus, drawn in place of the Workspace's; nil while the desktop is in front.
    var appMenus: [RealMenu]? { didSet { needsDisplay = true } }
    /// The real menu bar slot whose menu is open (0 the Apple menu), drawn selected.
    var realOpen: Int? { didSet { if realOpen != oldValue { needsDisplay = true } } }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var font: NSFont { PlatinumMenuController.font }
    private func width(_ s: String) -> CGFloat { ceil(s.size(withAttributes: [.font: font]).width) }
    private static let appleWidth: CGFloat = 34
    private var titles: [String] { appMenus?.map(\.title) ?? RhapsodyMenus.titles }

    /// The camera housing on a notched display, in the bar's coordinates: nothing is drawn there.
    var notch: ClosedRange<CGFloat>? {
        guard let screen = window?.screen ?? NSScreen.screens.first,
              let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea, l.width > 0, r.width > 0 else { return nil }
        return l.width...(screen.frame.width - r.width)
    }

    func titleRect(_ i: Int) -> NSRect {
        if let m = appMenus?[i] { return NSRect(x: m.frame.minX, y: 0, width: m.frame.width, height: bounds.height - 2) }
        var x = Self.appleWidth
        func step(_ w: CGFloat) -> CGFloat {   // a title that would run under the notch starts after it
            if let n = notch, x < n.upperBound, x + w > n.lowerBound { x = n.upperBound }
            return x
        }
        for t in RhapsodyMenus.titles.prefix(i) { x = step(width(t) + 16) + width(t) + 16 }
        return NSRect(x: step(width(RhapsodyMenus.titles[i]) + 16), y: 0, width: width(RhapsodyMenus.titles[i]) + 16, height: bounds.height - 2)
    }
    private var appleRect: NSRect { NSRect(x: 0, y: 0, width: Self.appleWidth, height: bounds.height - 2) }

    /// The front program at the right end: its icon and, unless hidden, its name.
    /// The Workspace Manager (the Finder) while the Workspace has the bar, as a click on the desktop
    /// made it the active program in DR2; otherwise the program in front.
    private var front: NSRunningApplication? {
        appMenus == nil ? NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == "com.apple.finder" } : NSWorkspace.shared.frontmostApplication
    }
    /// The name, shortened first when room runs out (the notch, the menus), so the icon and the
    /// switcher stay reachable.
    private var appName: String {
        let full = ApplicationMenuController.rhapsodyNameHidden ? "" : ApplicationMenuController.displayName(front?.processIdentifier == getpid()
            ? NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == "com.apple.finder" } : front)
        let menusEnd = titles.indices.last.map { titleRect($0).maxX } ?? Self.appleWidth
        let left = max(menusEnd, notch?.upperBound ?? 0) + 8
        let room = bounds.width - 8 - left - (16 + 6 + 12)
        guard room > 0, width(full) > room else { return room > 0 ? full : "" }
        var name = full
        while !name.isEmpty, width(name + "\u{2026}") > room { name.removeLast() }
        return name.isEmpty ? "" : name + "\u{2026}"
    }
    var appMenuRect: NSRect {
        let w = 16 + 6 + width(appName) + 12
        return NSRect(x: bounds.width - w - 8, y: 0, width: w, height: bounds.height - 2)
    }

    private func titleIndex(at p: NSPoint) -> Int? {
        if appMenuRect.contains(p) { return Self.appMenu }
        if appleRect.contains(p) { return Self.apple }
        return titles.indices.first { titleRect($0).contains(p) }
    }
    /// The titles whose menus are RetroMac's own (Platinum): the Workspace's and the application menu.
    private func isOwn(_ i: Int) -> Bool { i == Self.appMenu || i == Self.apple || (i >= 0 && appMenus == nil) }

    override func draw(_ dirtyRect: NSRect) {
        // Measured off DR2's desktop: a white top line, flat #DDDDDD, a #939393 line over the black rule.
        NSColor(white: 0xDD / 255.0, alpha: 1).setFill(); bounds.fill()
        NSColor.white.setFill(); NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
        NSColor(white: 0x93 / 255.0, alpha: 1).setFill(); NSRect(x: 0, y: bounds.height - 2, width: bounds.width, height: 1).fill()
        NSColor.black.setFill(); NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
        let navy = NSColor(srgbRed: 0, green: 0, blue: 0x55 / 255.0, alpha: 1)   // DR2's navy, #000055
        if realOpen == 0 || openTitle == Self.apple { navy.setFill(); appleRect.fill() }
        if let apple = RainbowAppleController.shared.appleImage() as NSImage? {
            let h: CGFloat = 16, w = h * apple.size.width / max(1, apple.size.height)
            apple.draw(in: NSRect(x: 12, y: (bounds.height - 1 - h) / 2, width: w, height: h), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        let textH = font.ascender - font.descender
        func label(_ s: String, in r: NSRect, open: Bool, inset: CGFloat = 8) {
            if open { navy.setFill(); r.fill() }
            s.draw(at: NSPoint(x: r.minX + inset, y: ((bounds.height - 1 - textH) / 2).rounded()),
                   withAttributes: [.font: font, .foregroundColor: open ? NSColor.white : NSColor.black])
        }
        if let appMenus {
            // Centred in the real title's width, so its menu drops under ours.
            for (i, m) in appMenus.enumerated() {
                let r = titleRect(i)
                label(m.title, in: r, open: realOpen == m.slot, inset: ((r.width - width(m.title)) / 2).rounded())
            }
        } else {
            for (i, t) in RhapsodyMenus.titles.enumerated() { label(t, in: titleRect(i), open: openTitle == i) }
        }
        let r = appMenuRect
        label(appName, in: r, open: openTitle == Self.appMenu, inset: 8 + 16 + 6)
        let icon = front?.processIdentifier == getpid()
            ? ApplicationMenuController.classicIcon(for: NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == "com.apple.finder" })
            : ApplicationMenuController.classicIcon(for: front)
        icon?.draw(in: NSRect(x: r.minX + 8, y: (bounds.height - 1 - 16) / 2, width: 16, height: 16), from: .zero,
                   operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    /// As on the Mac: a click opens a menu, and while one is open the pointer moves to the next title.
    override func mouseMoved(with event: NSEvent) {
        guard openTitle != nil, let i = titleIndex(at: convert(event.locationInWindow, from: nil)), isOwn(i) else { return }
        open(i)
    }
    override func mouseDown(with event: NSEvent) {
        guard let i = titleIndex(at: convert(event.locationInWindow, from: nil)) else { PlatinumMenuController.shared.dismissAll(); return }
        if openTitle == i { PlatinumMenuController.shared.dismissAll(); return }
        open(i)
    }

    /// Press and drag: along the bar the menus follow, over a menu its rows light up.
    override func mouseDragged(with event: NSEvent) {
        guard let open = openTitle, isOwn(open) else { return }
        if let i = titleIndex(at: convert(event.locationInWindow, from: nil)), isOwn(i), i != open { return self.open(i) }
        PlatinumMenuController.shared.track(screenPoint: NSEvent.mouseLocation)
    }

    /// Let go over a row: it is chosen. Let go clear of the bar and of a Workspace menu: the menu is
    /// torn off and stays where it was let go until its close box is clicked.
    override func mouseUp(with event: NSEvent) {
        guard let i = openTitle, isOwn(i) else { return }
        let menus = PlatinumMenuController.shared, p = NSEvent.mouseLocation
        if menus.release(screenPoint: p) { return }
        guard i >= 0, let menu = menus.openFrames.first, let bar = window?.frame,
              RhapsodyMenus.tearsOff(at: p, menu: menu, bar: bar) else { return }
        menus.dismissAll()
        RhapsodyMenuBarController.shared.tearOff(RhapsodyMenus.titles[i], at: p)
    }

    func open(_ i: Int) {
        guard openTitle != i, let window else { return }
        let menus = PlatinumMenuController.shared
        if menus.isOpen { menus.dismissAll() }
        if i == Self.apple, NSEvent.modifierFlags.contains(.option) { RhapsodyMenuBarController.shared.pressApple(); return }
        if !isOwn(i), let m = appMenus?[i] { RhapsodyMenuBarController.shared.press(m); return }
        let r = i == Self.appMenu ? appMenuRect : i == Self.apple ? appleRect : titleRect(i)
        let anchor = window.convertToScreen(convert(NSRect(x: r.minX, y: 0, width: r.width, height: bounds.height), to: nil))
        if i == Self.appMenu {
            // While the Workspace has the bar its menu is the Workspace Manager's (the Finder's).
            ApplicationMenuController.shared.openRhapsody(below: anchor, window: window, workspace: appMenus == nil)
        } else if i == Self.apple {
            menus.ignoreClickWindow = window
            menus.show(AppleMenuController.shared.rhapsodyItems(), below: anchor)
        } else {
            menus.ignoreClickWindow = window
            menus.show(RhapsodyMenus.items(RhapsodyMenus.titles[i]), below: anchor)
        }
        openTitle = i
        menus.onDismiss = { [weak self] in self?.openTitle = nil }
    }

    /// VoiceOver: the apple, the titles and the application menu, each opening its menu.
    private var axParts: [AccessibleHotspot] = []
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .menuBar }
    override func accessibilityChildren() -> [Any]? {
        axParts = [AccessibleHotspot.make(in: self, label: "Apple menu", rect: appleRect, role: .menuBarItem) { [weak self] in self?.open(Self.apple) }]
            + titles.indices.map { i in
            AccessibleHotspot.make(in: self, label: titles[i], rect: titleRect(i), role: .menuBarItem) { [weak self] in self?.open(i) }
        } + [AccessibleHotspot.make(in: self, label: "Application menu, \(appName)", rect: appMenuRect, role: .menuBarItem) { [weak self] in
            self?.open(Self.appMenu)
        }]
        return axParts
    }
}

/// A Workspace menu torn off the bar (apps.png, FileManager's): DR2's navy title strip with a close
/// box and the menu's name in white over the menu's rows, floating until its close box is clicked,
/// through app switches. The rows are read again when the pointer comes over it and after each
/// click, so they say what the Workspace can do now.
final class RhapsodyTornOffMenu: NSPanel {
    let menuTitle: String
    var onClose: () -> Void = {}
    private let strip: RhapsodyTornOffTitle
    private var rows: PlatinumMenuView?
    /// Measured off apps.png: 21 px from the strip's top line to its bottom line, which the rows' top line covers.
    static let stripHeight: CGFloat = 20

    init(title: String) {
        menuTitle = title
        strip = RhapsodyTornOffTitle(frame: .zero)
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        isOpaque = false; backgroundColor = .clear; hasShadow = false; hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .ignoresCycle]
        self.title = title   // what VoiceOver calls it
        contentView = NSView()
        strip.title = title
        strip.onClose = { [weak self] in self?.orderOut(nil); self?.onClose() }
        contentView?.addSubview(strip)
        reload()
    }

    /// The rows as last drawn: titles, dimming and ticks.
    private var drawn = ""

    func reload() {
        let items = RhapsodyMenus.items(menuTitle)
        let now = items.map { "\($0.title)|\($0.dimmed)|\($0.ticked)" }.joined(separator: "\n")
        guard now != drawn || rows == nil else { return }
        drawn = now
        let top = frame.maxY
        rows?.removeFromSuperview()
        let v = PlatinumMenuView(items: items, level: 0, controller: .shared)
        let size = v.intrinsicSize
        let width = max(size.width, strip.minWidth)
        v.frame = NSRect(x: 0, y: 0, width: width, height: size.height)
        strip.frame = NSRect(x: 0, y: size.height - 1, width: width - 1, height: Self.stripHeight + 1)   // its bottom line on the rows' top line
        contentView?.addSubview(v, positioned: .below, relativeTo: strip)
        rows = v
        let wasPlaced = frame.height > 0
        setContentSize(NSSize(width: width, height: size.height - 1 + Self.stripHeight + 1))
        if wasPlaced { setFrameTopLeftPoint(NSPoint(x: frame.minX, y: top)) }
    }

    override func sendEvent(_ event: NSEvent) {
        super.sendEvent(event)
        if event.type == .leftMouseDown || event.type == .mouseEntered { DispatchQueue.main.async { [weak self] in self?.reload() } }
        if event.type == .mouseExited { rows?.setHovered(-1) }   // no row stays lit once the pointer has gone
    }
}

/// The torn-off menu's title strip: black lines top and bottom, a #55558E line under the top one
/// and #000039 over the bottom one, navy between; the close box 6 px in, the name in white after it.
final class RhapsodyTornOffTitle: NSView {
    var title = ""
    var onClose: () -> Void = {}
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    private var font: NSFont { PlatinumMenuController.font }
    var minWidth: CGFloat { 22 + ceil(title.size(withAttributes: [.font: font]).width) + 12 }
    private var closeRect: NSRect { NSRect(x: 6, y: 6, width: 11, height: 11) }

    private static func rgb(_ v: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }

    override func draw(_ dirtyRect: NSRect) {
        let b = bounds
        Self.rgb(0x000055).setFill(); b.fill()
        NSColor.black.setFill()
        NSRect(x: 0, y: 0, width: b.width, height: 1).fill(); NSRect(x: 0, y: b.maxY - 1, width: b.width, height: 1).fill()
        NSRect(x: 0, y: 0, width: 1, height: b.height).fill(); NSRect(x: b.maxX - 1, y: 0, width: 1, height: b.height).fill()
        Self.rgb(0x55558E).setFill(); NSRect(x: 1, y: 1, width: b.width - 2, height: 1).fill()
        Self.rgb(0x000039).setFill(); NSRect(x: 1, y: b.maxY - 2, width: b.width - 2, height: 1).fill()
        // The close box, sunk: dark along the top and left, #9999BB along the bottom and right.
        let c = closeRect
        Self.rgb(0x000011).setFill(); NSRect(x: c.minX, y: c.minY, width: c.width, height: 1).fill(); NSRect(x: c.minX, y: c.minY, width: 1, height: c.height).fill()
        Self.rgb(0x9999BB).setFill(); NSRect(x: c.minX, y: c.maxY - 1, width: c.width, height: 1).fill(); NSRect(x: c.maxX - 1, y: c.minY, width: 1, height: c.height).fill()
        Self.rgb(0x383873).setFill(); c.insetBy(dx: 2, dy: 2).fill()
        let textH = font.ascender - font.descender
        title.draw(at: NSPoint(x: 22, y: ((b.height - textH) / 2).rounded()), withAttributes: [.font: font, .foregroundColor: NSColor.white])
    }

    /// The close box closes; the rest of the strip moves the menu.
    override func mouseDown(with event: NSEvent) {
        if closeRect.insetBy(dx: -2, dy: -2).contains(convert(event.locationInWindow, from: nil)) { onClose() } else { window?.performDrag(with: event) }
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { title }
    override func accessibilityChildren() -> [Any]? {
        [AccessibleHotspot.make(in: self, label: "Close \(title)", rect: closeRect) { [weak self] in self?.onClose() }]
    }
}
