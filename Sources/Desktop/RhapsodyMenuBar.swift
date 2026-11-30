import AppKit

/// Rhapsody DR2's menu bar while the Workspace Manager has the focus (desktop-16x10-*.png): the
/// coloured apple, File, Edit, View, Tools, Window, Services and Help on the left, the front
/// program's icon and name at the right end. It lies over the Mac's menu bar only while the
/// desktop is in front — the Finder with no window of its own in front, or RetroMac's Applications
/// window; any other app keeps its own macOS menus, as GEM's bar does (`GEMDesktopController`).
final class RhapsodyMenuBarController {
    static let shared = RhapsodyMenuBarController()
    private var bar: NSPanel?
    private var observers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var clickMonitor: Any?

    func update() {
        guard AppSettings.shared.dockEnabled, !AppSettings.shared.dockOnly, RetroFrameTheme.isRhapsody else { hide(); return }
        show()
    }

    func hide() {
        observers.forEach(NotificationCenter.default.removeObserver); observers = []
        workspaceObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver); workspaceObservers = []
        if let m = clickMonitor { NSEvent.removeMonitor(m); clickMonitor = nil }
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
                                  NSWorkspace.didTerminateApplicationNotification].map {
                ws.addObserver(forName: $0, object: nil, queue: .main) { [weak self] _ in self?.followFront() }
            }
            // A click into another app's window gives that app its menus back.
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
    func followFront() {
        let front = NSWorkspace.shared.frontmostApplication
        guard let front else { setBar(true); return }
        if front.processIdentifier == getpid() {
            let key = NSApp.keyWindow
            setBar(key == nil || key === AppFolderController.shared.window || key === bar); return
        }
        if front.bundleIdentifier == "com.apple.finder" { setBar(!GEMDesktopController.windowInFront(of: front.processIdentifier)); return }
        setBar(false)
    }

    func desktopClicked() { if bar != nil { setBar(true) } }

    private func setBar(_ up: Bool) {
        guard let bar else { return }
        if up { bar.orderFrontRegardless(); barView?.needsDisplay = true } else {
            if bar.isVisible, PlatinumMenuController.shared.isOpen { PlatinumMenuController.shared.dismissAll() }
            bar.orderOut(nil)
        }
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
    /// The open title: an index into `RhapsodyMenus.titles`, or `appMenu`.
    private(set) var openTitle: Int? { didSet { needsDisplay = true } }
    static let appMenu = -1
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var font: NSFont { PlatinumMenuController.font }
    private func width(_ s: String) -> CGFloat { ceil(s.size(withAttributes: [.font: font]).width) }
    private static let appleWidth: CGFloat = 34

    func titleRect(_ i: Int) -> NSRect {
        var x = Self.appleWidth
        for t in RhapsodyMenus.titles.prefix(i) { x += width(t) + 16 }
        return NSRect(x: x, y: 0, width: width(RhapsodyMenus.titles[i]) + 16, height: bounds.height - 2)
    }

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
        return RhapsodyMenus.titles.indices.first { titleRect($0).contains(p) }
    }

    override func draw(_ dirtyRect: NSRect) {
        // Measured off DR2's desktop: a white top line, flat #DDDDDD, a #939393 line over the black rule.
        NSColor(white: 0xDD / 255.0, alpha: 1).setFill(); bounds.fill()
        NSColor.white.setFill(); NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
        NSColor(white: 0x93 / 255.0, alpha: 1).setFill(); NSRect(x: 0, y: bounds.height - 2, width: bounds.width, height: 1).fill()
        NSColor.black.setFill(); NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
        if let apple = RainbowAppleController.shared.appleImage() as NSImage? {
            let h: CGFloat = 16, w = h * apple.size.width / max(1, apple.size.height)
            apple.draw(in: NSRect(x: 12, y: (bounds.height - 1 - h) / 2, width: w, height: h), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        let textH = font.ascender - font.descender
        func label(_ s: String, in r: NSRect, open: Bool, inset: CGFloat = 8) {
            if open { NSColor(srgbRed: 0, green: 0, blue: 0x55 / 255.0, alpha: 1).setFill(); r.fill() }   // DR2's navy, #000055
            s.draw(at: NSPoint(x: r.minX + inset, y: ((bounds.height - 1 - textH) / 2).rounded()),
                   withAttributes: [.font: font, .foregroundColor: open ? NSColor.white : NSColor.black])
        }
        for (i, t) in RhapsodyMenus.titles.enumerated() { label(t, in: titleRect(i), open: openTitle == i) }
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
        guard openTitle != nil, let i = titleIndex(at: convert(event.locationInWindow, from: nil)) else { return }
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

    /// VoiceOver: the seven titles and the application menu, each opening its menu.
    private var axParts: [AccessibleHotspot] = []
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .menuBar }
    override func accessibilityChildren() -> [Any]? {
        axParts = RhapsodyMenus.titles.indices.map { i in
            AccessibleHotspot.make(in: self, label: RhapsodyMenus.titles[i], rect: titleRect(i), role: .menuBarItem) { [weak self] in self?.open(i) }
        } + [AccessibleHotspot.make(in: self, label: "Application menu, \(appName)", rect: appMenuRect, role: .menuBarItem) { [weak self] in
            self?.open(Self.appMenu)
        }]
        return axParts
    }
}
