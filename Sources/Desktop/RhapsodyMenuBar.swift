import AppKit
import ApplicationServices
import SkyLightBridge

/// Rhapsody DR2's menu bar (desktop-16x10-*.png): the coloured apple, the menus and the front
/// program's icon and name at the right end, over the Mac's menu bar. While the desktop is in
/// front (the Finder with no window of its own in front, or RetroMac's Applications window) it
/// carries the Workspace Manager's File, Edit, View, Tools, Window, Services and Help; any other
/// app's menus are read through Accessibility and drawn in Rhapsody's style over the real ones,
/// and a click presses the real title so the app's own menu drops beneath. The apple opens the
/// real Apple menu. Without Accessibility, or for an app without menus, the bar steps aside.
final class RhapsodyMenuBarController {
    static let shared = RhapsodyMenuBarController()
    private var bar: NSPanel?
    private var observers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var clickMonitor: Any?
    /// Reads of the front app's menu bar and the poll of an open menu.
    private let axQueue = DispatchQueue(label: "com.retromac.rhapsody.ax", qos: .userInitiated)
    /// AXPress on a menu title answers only once its menu has closed, so it waits apart from the reads.
    private let pressQueue = DispatchQueue(label: "com.retromac.rhapsody.axpress", qos: .userInitiated)
    private var pollTimer: Timer?
    private var polling = false

    func update() {
        guard AppSettings.shared.dockEnabled, !AppSettings.shared.dockOnly, RetroFrameTheme.isRhapsody else { hide(); return }
        show()
    }

    func hide() {
        observers.forEach(NotificationCenter.default.removeObserver); observers = []
        workspaceObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver); workspaceObservers = []
        if let m = clickMonitor { NSEvent.removeMonitor(m); clickMonitor = nil }
        pollTimer?.invalidate(); pollTimer = nil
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
            let nc = NotificationCenter.default, ws = NSWorkspace.shared.notificationCenter
            observers = [
                nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.layout() },
                nc.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] _ in self?.followFront() },
            ]
            workspaceObservers = [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didLaunchApplicationNotification,
                                  NSWorkspace.didTerminateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification].map {
                ws.addObserver(forName: $0, object: nil, queue: .main) { [weak self] _ in self?.followFront() }
            }
            // A click into another app's window gives the bar that app's menus.
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] _ in
                DispatchQueue.main.async { self?.followFront() }
            }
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
        let front = NSWorkspace.shared.frontmostApplication
        guard let front else { showWorkspace(); return }
        if front.processIdentifier == getpid() {
            let key = NSApp.keyWindow
            if key == nil || key === AppFolderController.shared.window || key === bar { showWorkspace() } else { setBar(false) }
            return
        }
        if front.bundleIdentifier == "com.apple.finder", !GEMDesktopController.windowInFront(of: front.processIdentifier) { showWorkspace(); return }
        if let uuid = NSScreen.screens.first?.displayUUID, skb_display_shows_fullscreen_space(uuid as CFString) { setBar(false); return }
        let pid = front.processIdentifier, width = NSScreen.screens.first?.frame.width ?? 0
        axQueue.async { [weak self] in
            let menus = Self.readMenus(pid: pid, barWidth: width)
            DispatchQueue.main.async {
                guard let self, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
                if menus.isEmpty { self.setBar(false); return }   // no menus, or no Accessibility: the Mac's own bar
                self.barView?.appMenus = menus
                self.setBar(true)
            }
        }
    }

    private func showWorkspace() { barView?.appMenus = nil; setBar(true) }

    func desktopClicked() { if bar != nil { showWorkspace() } }

    // MARK: - The real menus

    /// The front app's menu titles (`AXMenuBar`'s children) with where they sit on the bar.
    private static func readMenus(pid: pid_t, barWidth: CGFloat) -> [RhapsodyRealMenu] {
        guard AXIsProcessTrusted(), let items = menuBarItems(pid: pid) else { return [] }
        let raw = items.enumerated().map { slot, item -> RhapsodyRealMenu in
            var t: CFTypeRef?, p: CFTypeRef?, s: CFTypeRef?
            var pos = CGPoint(x: -1, y: -1), size = CGSize.zero
            AXUIElementCopyAttributeValue(item, kAXTitleAttribute as CFString, &t)
            if AXUIElementCopyAttributeValue(item, kAXPositionAttribute as CFString, &p) == .success, let p { AXValueGetValue(p as! AXValue, .cgPoint, &pos) }
            if AXUIElementCopyAttributeValue(item, kAXSizeAttribute as CFString, &s) == .success, let s { AXValueGetValue(s as! AXValue, .cgSize, &size) }
            return RhapsodyRealMenu(slot: slot, title: t as? String ?? "", frame: CGRect(origin: pos, size: size), element: item)
        }
        return RhapsodyRealMenu.onBar(raw, barWidth: barWidth)
    }

    private static func menuBarItems(pid: pid_t) -> [AXUIElement]? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)   // a busy app must not hold the queue for AX's six seconds
        var mb: CFTypeRef?, ch: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXMenuBarAttribute as CFString, &mb) == .success, let mb,
              CFGetTypeID(mb) == AXUIElementGetTypeID(),
              AXUIElementCopyAttributeValue(mb as! AXUIElement, kAXChildrenAttribute as CFString, &ch) == .success,
              let items = ch as? [AXUIElement], !items.isEmpty else { return nil }
        return items
    }

    /// A click on the apple: the real Apple menu, the first title of the front app's menu bar. RetroMac
    /// has no menu bar of its own (it is an agent), so while it is in front the Finder's serves.
    func pressApple() {
        guard AXIsProcessTrusted() else { return }
        var app = NSWorkspace.shared.frontmostApplication
        if app == nil || app?.processIdentifier == getpid() { app = NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == "com.apple.finder" } }
        guard let pid = app?.processIdentifier else { return }
        press(pid: pid, slot: 0, element: nil)
    }

    /// A click on one of the front app's titles: its real menu opens under ours.
    func press(_ menu: RhapsodyRealMenu) {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
        press(pid: pid, slot: menu.slot, element: menu.element)
    }

    private func press(pid: pid_t, slot: Int, element: AXUIElement?) {
        barView?.realOpen = slot
        pressQueue.async { [weak self] in
            guard let items = Self.menuBarItems(pid: pid), slot < items.count else {
                DispatchQueue.main.async { self?.barView?.realOpen = nil }; return
            }
            let item = element ?? items[slot]
            DispatchQueue.main.async { self?.pollOpenMenu(pid: pid, items: items, since: Date()) }
            AXUIElementSetMessagingTimeout(item, 0.25)   // the press is delivered; its answer only comes when the menu closes
            AXUIElementPerformAction(item, kAXPressAction as CFString)
        }
    }

    /// While the real menu is open its title is drawn selected; the user may slide along to the
    /// next title, so the open one is read each tenth of a second (AXSelected), and when the menu
    /// has closed the titles are read again, as an app may change them from its menus.
    private func pollOpenMenu(pid: pid_t, items: [AXUIElement], since: Date) {
        pollTimer?.invalidate()
        polling = false
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] timer in
            guard let self, !self.polling else { return }
            self.polling = true
            self.axQueue.async {
                let slot = items.firstIndex { item in
                    var v: CFTypeRef?
                    return AXUIElementCopyAttributeValue(item, kAXSelectedAttribute as CFString, &v) == .success && (v as? Bool) == true
                }
                let menuUp = Self.menuWindowUp(pid: pid)
                DispatchQueue.main.async {
                    self.polling = false
                    guard self.pollTimer === timer else { return }
                    if let slot { self.barView?.realOpen = slot; return }
                    // A menu takes a moment to come up; and should AX not say which title is open, its window does.
                    if menuUp || Date().timeIntervalSince(since) < 0.6 { return }
                    timer.invalidate(); self.pollTimer = nil
                    self.barView?.realOpen = nil
                    self.followFront()
                }
            }
        }
    }

    /// Whether the app has a menu open: one of its windows at the pop-up menu level is on screen.
    private static func menuWindowUp(pid: pid_t) -> Bool {
        let level = Int(CGWindowLevelForKey(.popUpMenuWindow))
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains { $0[kCGWindowLayer as String] as? Int == level && ($0[kCGWindowOwnerPID as String] as? Int).map(pid_t.init) == pid }
    }

    private func setBar(_ up: Bool) {
        guard let bar else { return }
        if up { bar.orderFrontRegardless(); barView?.needsDisplay = true } else {
            if bar.isVisible, PlatinumMenuController.shared.isOpen { PlatinumMenuController.shared.dismissAll() }
            bar.orderOut(nil)
        }
    }
}

/// One title of the front app's real menu bar: its place among `AXMenuBar`'s children (0 is the
/// Apple menu), its title and its frame in Accessibility's coordinates (top-left of the main display,
/// which is where the bar lies, so x on the screen is x on the bar).
struct RhapsodyRealMenu {
    let slot: Int
    let title: String
    let frame: CGRect
    var element: AXUIElement? = nil

    /// The titles the bar draws: not the Apple menu (the apple stays ours), none without a title,
    /// and only those in the main display's menu bar.
    static func onBar(_ items: [RhapsodyRealMenu], barWidth: CGFloat) -> [RhapsodyRealMenu] {
        items.filter { $0.slot > 0 && !$0.title.isEmpty && $0.frame.width > 0 && abs($0.frame.minY) < 1
            && $0.frame.minX >= 0 && $0.frame.maxX <= barWidth }
    }
}

/// The Workspace Manager's menus. File and Edit act on what is selected, View offers the one view
/// there is, Window the theme's own windows, Help the theme's Read Me. Tools and Services carry
/// only what DR2's screenshots show elsewhere (Show Processes); no other title is made up.
enum RhapsodyMenus {
    static let titles = ["File", "Edit", "View", "Tools", "Window", "Services", "Help"]

    static func items(_ title: String) -> [PlatinumMenuItem] {
        let icons = DesktopIconsController.shared
        let catalogue = AppFolderController.shared
        let selected = icons.selectedEntry
        switch title {
        case "File":
            return [.action("Open", dimmed: selected == nil) { if let e = selected { DesktopLauncher.launch(e) } },
                    .action("Open Applications") { catalogue.show() },
                    .separator(),
                    .action("Close Window", dimmed: !catalogue.isVisible) { catalogue.close() }]
        case "Edit":
            return ["Undo", "Cut", "Copy", "Paste"].map { PlatinumMenuItem.action($0, dimmed: true) {} }
                + [.separator(), .action("Select All", dimmed: true) {}]
        case "View":
            return [.action("Icons", ticked: true) {}]
        case "Tools":
            return [.action("Processes") { RhapsodyMenus.showProcesses() }]
        case "Window":
            return [.action("Applications", ticked: catalogue.isVisible) { catalogue.show() },
                    .separator(),
                    .action("Close Window", dimmed: !catalogue.isVisible) { catalogue.close() }]
        case "Services":
            return [.action("No Services Apply", dimmed: true) {}]
        default:
            return [.action("Rhapsody Help") { ThemeReadmeController.shared.showForActiveTheme() }]
        }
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
    var appMenus: [RhapsodyRealMenu]? { didSet { needsDisplay = true } }
    /// The real menu bar slot whose menu is open (0 the Apple menu), drawn selected.
    var realOpen: Int? { didSet { if realOpen != oldValue { needsDisplay = true } } }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var font: NSFont { PlatinumMenuController.font }
    private func width(_ s: String) -> CGFloat { ceil(s.size(withAttributes: [.font: font]).width) }
    private static let appleWidth: CGFloat = 34
    private var titles: [String] { appMenus?.map(\.title) ?? RhapsodyMenus.titles }

    func titleRect(_ i: Int) -> NSRect {
        if let m = appMenus?[i] { return NSRect(x: m.frame.minX, y: 0, width: m.frame.width, height: bounds.height - 2) }
        var x = Self.appleWidth
        for t in RhapsodyMenus.titles.prefix(i) { x += width(t) + 16 }
        return NSRect(x: x, y: 0, width: width(RhapsodyMenus.titles[i]) + 16, height: bounds.height - 2)
    }
    private var appleRect: NSRect { NSRect(x: 0, y: 0, width: Self.appleWidth, height: bounds.height - 2) }

    /// The front program at the right end: its icon and, unless hidden, its name.
    private var front: NSRunningApplication? { NSWorkspace.shared.frontmostApplication }
    private var appName: String {
        ApplicationMenuController.rhapsodyNameHidden ? "" : ApplicationMenuController.displayName(front?.processIdentifier == getpid()
            ? NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == "com.apple.finder" } : front)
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
    private func isOwn(_ i: Int) -> Bool { i == Self.appMenu || (i >= 0 && appMenus == nil) }

    override func draw(_ dirtyRect: NSRect) {
        // Measured off DR2's desktop: a white top line, flat #DDDDDD, a #939393 line over the black rule.
        NSColor(white: 0xDD / 255.0, alpha: 1).setFill(); bounds.fill()
        NSColor.white.setFill(); NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
        NSColor(white: 0x93 / 255.0, alpha: 1).setFill(); NSRect(x: 0, y: bounds.height - 2, width: bounds.width, height: 1).fill()
        NSColor.black.setFill(); NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
        let navy = NSColor(srgbRed: 0, green: 0, blue: 0x55 / 255.0, alpha: 1)   // DR2's navy, #000055
        if realOpen == 0 { navy.setFill(); appleRect.fill() }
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

    func open(_ i: Int) {
        guard openTitle != i, let window else { return }
        let menus = PlatinumMenuController.shared
        if menus.isOpen { menus.dismissAll() }
        if i == Self.apple { RhapsodyMenuBarController.shared.pressApple(); return }
        if !isOwn(i), let m = appMenus?[i] { RhapsodyMenuBarController.shared.press(m); return }
        let r = i == Self.appMenu ? appMenuRect : titleRect(i)
        let anchor = window.convertToScreen(convert(NSRect(x: r.minX, y: 0, width: r.width, height: bounds.height), to: nil))
        if i == Self.appMenu {
            ApplicationMenuController.shared.openRhapsody(below: anchor, window: window)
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
