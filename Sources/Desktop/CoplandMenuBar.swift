import AppKit
import ApplicationServices
import Carbon

/// Copland D11E4's menu bar over the Mac's (the guest's 01_desktop: the rainbow apple, the front
/// app's titles, and at the right the keyboard's flag, "Help" and the front app's small icon). The
/// titles are the real ones, read and pressed through `RealMenuMirror` as Rhapsody's are; with the
/// desktop in front they are the Finder's, which the desktop is. It covers the whole bar, the
/// Mac's status items too (Maik, 9 December 2026); the button at its right end puts it away until
/// the pointer has left the menu bar, so the clock, Control Center and the rest are one click away.
/// Without Accessibility, for an app without menus and on a full-screen Space the bar steps aside
/// for the Mac's.
final class CoplandMenuBarController {
    static let shared = CoplandMenuBarController()
    private var bar: NSPanel?
    private let mirror = RealMenuMirror("copland")
    private var observers: [NSObjectProtocol] = []
    private var inputObserver: NSObjectProtocol?
    /// The app whose menus the bar shows: the front app, or the Finder for the desktop.
    private(set) var menuPID: pid_t?
    /// The Mac's bar is shown on request: the bar stays away until the pointer has left it.
    private(set) var revealed = false
    private var revealTimer: Timer?
    /// The localized names of the Help menu: the Finder's last title, and English.
    private(set) var helpTitles: Set<String> = ["Help"]

    var barView: CoplandMenuBarView? { bar?.contentView as? CoplandMenuBarView }

    func update() {
        guard AppSettings.shared.dockEnabled, !AppSettings.shared.dockOnly, !AppSettings.shared.hideMenuBar,
              PlatinumBar.isCopland else { hide(); return }
        show()
    }

    func hide() {
        observers.forEach(NotificationCenter.default.removeObserver); observers = []
        if let o = inputObserver { DistributedNotificationCenter.default().removeObserver(o); inputObserver = nil }
        mirror.stop()
        revealTimer?.invalidate(); revealTimer = nil; revealed = false
        if bar?.isVisible == true, PlatinumMenuController.shared.isOpen { PlatinumMenuController.shared.dismissAll() }
        bar?.orderOut(nil); bar = nil
        menuPID = nil
    }

    private func show() {
        if bar == nil {
            let b = TopEdgePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            b.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)   // over the Mac's menu bar and the apple cover
            b.isOpaque = true; b.hasShadow = false; b.hidesOnDeactivate = false
            b.acceptsMouseMovedEvents = true
            b.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            b.title = "Menu Bar"   // what VoiceOver calls it
            b.contentView = CoplandMenuBarView(frame: .zero)
            bar = b
            observers = [
                NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                    self?.layout(); self?.followFront()
                },
            ]
            inputObserver = DistributedNotificationCenter.default().addObserver(
                forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil, queue: .main) { [weak self] _ in
                self?.barView?.needsDisplay = true
            }
            mirror.openChanged = { [weak self] slot in self?.barView?.realOpen = slot }
            mirror.start { [weak self] in self?.followFront() }
            if let finder = Self.finder?.processIdentifier {
                mirror.read(pid: finder) { [weak self] menus in
                    if let last = menus.last?.title, self?.helpTitles.insert(last).inserted == true { self?.followFront() }
                }
            }
        }
        layout()
        followFront()
    }

    private func layout() {
        guard let bar, let screen = NSScreen.screens.first else { return }
        let h = max(22, screen.frame.maxY - screen.visibleFrame.maxY)
        let frame = NSRect(x: screen.frame.minX, y: screen.frame.maxY - h, width: screen.frame.width, height: h)
        if bar.frame != frame { bar.setFrame(frame, display: true) }
        barView?.needsDisplay = true
        if bar.isVisible, barView?.overflows == true { setBar(false) }
    }

    static var finder: NSRunningApplication? {
        NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == "com.apple.finder" }
    }

    /// The desktop shows the Finder's menus, any other app its own; RetroMac's other windows and a
    /// full-screen Space get the Mac's bar.
    func followFront() {
        guard bar != nil, !revealed else { return }
        let key = NSApp.keyWindow
        mirror.follow(ownDesktopKey: key == nil || key === bar) { [weak self] shown in
            guard let self else { return }
            switch shown {
            case .desktop:
                guard let finder = Self.finder?.processIdentifier else { return self.setBar(false) }
                self.mirror.read(pid: finder) { [weak self] menus in
                    guard let self, self.bar != nil else { return }
                    if menus.isEmpty { return self.setBar(false) }
                    self.show(menus, of: finder)
                }
            case .menus(let menus):
                if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier { self.show(menus, of: pid) }
            case .macBar: self.setBar(false)
            }
        }
    }

    private func show(_ menus: [RealMenu], of pid: pid_t) {
        menuPID = pid
        let split = Self.split(menus, helpTitles: helpTitles)
        barView?.appMenus = split.titles
        barView?.help = split.help
        setBar(barView?.overflows == false)
    }

    /// The Help menu moves to the right end, as in Copland: it is the last title, under the
    /// system's name for Help; the rest stay where the app puts them.
    static func split(_ menus: [RealMenu], helpTitles: Set<String>) -> (titles: [RealMenu], help: RealMenu?) {
        guard let last = menus.last, helpTitles.contains(last.title) else { return (menus, nil) }
        return (Array(menus.dropLast()), last)
    }

    private func setBar(_ up: Bool) {
        guard let bar else { return }
        if up { bar.orderFrontRegardless(); barView?.needsDisplay = true } else {
            if bar.isVisible, PlatinumMenuController.shared.isOpen { PlatinumMenuController.shared.dismissAll() }
            bar.orderOut(nil)
        }
    }

    // MARK: - Pressing

    func pressApple() {
        guard AXIsProcessTrusted() else { return }
        var app = NSWorkspace.shared.frontmostApplication
        if app == nil || app?.processIdentifier == getpid() { app = Self.finder }
        guard let pid = app?.processIdentifier else { return }
        mirror.press(pid: pid, slot: 0, element: nil)
    }

    func press(_ menu: RealMenu) {
        guard let pid = menuPID else { return }
        mirror.press(pid: pid, slot: menu.slot, element: menu.element)
    }

    // MARK: - The Mac's own bar

    /// The bar's button: away until the pointer has left the menu bar for a moment and no menu
    /// is open (the pointer may be in a status item's menu below the bar), then back.
    func revealMac() {
        guard let bar else { return }
        revealed = true
        setBar(false)
        let barBottom = bar.frame.minY
        var awaySince: Date?
        revealTimer?.invalidate()
        revealTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            if NSEvent.mouseLocation.y >= barBottom - 4 || Self.menuUp() { awaySince = nil; return }
            let since = awaySince ?? Date()
            awaySince = since
            guard Date().timeIntervalSince(since) >= 1 else { return }
            timer.invalidate(); self.revealTimer = nil
            self.revealed = false
            self.followFront()
        }
    }

    /// Whether any app has a menu open: a window at the pop-up menu level is on screen.
    private static func menuUp() -> Bool {
        let level = Int(CGWindowLevelForKey(.popUpMenuWindow))
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains { $0[kCGWindowLayer as String] as? Int == level }
    }
}

/// The keyboard's input sources, for Copland's flag: the one selected and the ones that can be.
enum KeyboardInputSources {
    static var current: TISInputSource? { TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() }

    static var selectable: [TISInputSource] {
        let filter = [kTISPropertyInputSourceIsSelectCapable as String: true,
                      kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as String] as CFDictionary
        return (TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource]) ?? []
    }

    static func string(_ s: TISInputSource, _ key: CFString) -> String? {
        guard let p = TISGetInputSourceProperty(s, key) else { return nil }
        return Unmanaged<CFString>.fromOpaque(p).takeUnretainedValue() as String
    }

    static func name(_ s: TISInputSource) -> String { string(s, kTISPropertyLocalizedName) ?? "Keyboard" }

    static func icon(_ s: TISInputSource) -> NSImage? {
        if let p = TISGetInputSourceProperty(s, kTISPropertyIconImageURL) {
            let url = Unmanaged<CFURL>.fromOpaque(p).takeUnretainedValue() as URL
            if let img = NSImage(contentsOf: url) { return img }
        }
        if let p = TISGetInputSourceProperty(s, kTISPropertyIconRef) {
            return NSImage(iconRef: OpaquePointer(p))
        }
        return nil
    }
}

final class CoplandMenuBarView: NSView {
    enum Own: Equatable { case apple, keyboard, help, app }
    /// RetroMac's addition at the right end: shows the Mac's own bar.
    private var revealRect: NSRect {
        var end = bounds.width - 6
        if let n = notch, end > n.lowerBound, end - 22 < n.upperBound { end = n.lowerBound - 6 }
        return NSRect(x: end - 22, y: 0, width: 22, height: bounds.height - 2)
    }
    /// RetroMac's own menu that is open (the apple, the flag, Help, the application menu).
    private(set) var openOwn: Own? { didSet { needsDisplay = true } }
    var appMenus: [RealMenu] = [] { didSet { needsDisplay = true } }
    var help: RealMenu? { didSet { needsDisplay = true } }
    /// The real menu bar slot whose menu is open (0 the Apple menu), drawn selected.
    var realOpen: Int? { didSet { if realOpen != oldValue { needsDisplay = true } } }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var font: NSFont { PlatinumMenuController.font }
    private func width(_ s: String) -> CGFloat { ceil(s.size(withAttributes: [.font: font]).width) }
    private static let appleWidth: CGFloat = 34
    private let helpTitle = "Help"

    private var notch: ClosedRange<CGFloat>? {
        guard let screen = window?.screen ?? NSScreen.screens.first,
              let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea, l.width > 0, r.width > 0 else { return nil }
        return l.width...(screen.frame.width - r.width)
    }

    /// The right group, measured off the guest at 640×480: the flag, 13 px, "Help", 15 px, the
    /// app's 16 px icon, 15 px to the end. It ends before the notch when it would run under it.
    var appRect: NSRect {
        var end = revealRect.minX - 9
        if let n = notch, end > n.lowerBound, end - groupWidth < n.upperBound { end = n.lowerBound - 8 }
        return NSRect(x: end - 16 - 4, y: 0, width: 24, height: bounds.height - 2)
    }
    var helpRect: NSRect {
        let w = width(helpTitle) + 12
        return NSRect(x: appRect.minX - 9 - w, y: 0, width: w, height: bounds.height - 2)
    }
    var keyboardRect: NSRect { NSRect(x: helpRect.minX - 7 - 24, y: 0, width: 24, height: bounds.height - 2) }
    private var groupWidth: CGFloat { 16 + 13 + width(helpTitle) + 15 + 16 }
    private var appleRect: NSRect { NSRect(x: 0, y: 0, width: Self.appleWidth, height: bounds.height - 2) }

    /// The titles that fit left of the right group.
    private var shownMenus: [RealMenu] { appMenus.filter { $0.frame.maxX <= keyboardRect.minX - 4 } }
    /// A title would run under the right group or past the bar (on a notched display the Mac puts
    /// the last ones right of the notch): the bar steps aside, as a menu must stay reachable.
    var overflows: Bool { shownMenus.count < appMenus.count }
    private func titleRect(_ m: RealMenu) -> NSRect { NSRect(x: m.frame.minX, y: 0, width: m.frame.width, height: bounds.height - 2) }

    private var front: NSRunningApplication? {
        guard let pid = CoplandMenuBarController.shared.menuPID else { return nil }
        return NSRunningApplication(processIdentifier: pid)
    }

    override func draw(_ dirtyRect: NSRect) {
        // Measured off the guest: a white top line, flat #DDDDDD, a #999999 line over the black rule.
        NSColor(white: 0xDD / 255.0, alpha: 1).setFill(); bounds.fill()
        NSColor.white.setFill(); NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
        NSColor(white: 0x99 / 255.0, alpha: 1).setFill(); NSRect(x: 0, y: bounds.height - 2, width: bounds.width, height: 1).fill()
        NSColor.black.setFill(); NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
        let hilite = NSColor.black
        if realOpen == 0 || openOwn == .apple { hilite.setFill(); appleRect.fill() }
        let apple = RainbowAppleController.shared.appleImage()
        let ah: CGFloat = 16, aw = ah * apple.size.width / max(1, apple.size.height)
        apple.draw(in: NSRect(x: 10, y: (bounds.height - 1 - ah) / 2, width: aw, height: ah), from: .zero,
                   operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        let textH = font.ascender - font.descender
        func label(_ s: String, in r: NSRect, open: Bool, dimmed: Bool = false) {
            if open { hilite.setFill(); r.fill() }
            let colour: NSColor = open ? .white : dimmed ? NSColor(white: 0x88 / 255.0, alpha: 1) : .black
            s.draw(at: NSPoint(x: r.minX + ((r.width - width(s)) / 2).rounded(), y: ((bounds.height - 1 - textH) / 2).rounded()),
                   withAttributes: [.font: font, .foregroundColor: colour])
        }
        for m in shownMenus { label(m.title, in: titleRect(m), open: realOpen == m.slot) }
        func picture(_ img: NSImage?, in r: NSRect, open: Bool) {
            if open { hilite.setFill(); r.fill() }
            img?.draw(in: NSRect(x: r.midX - 8, y: ((bounds.height - 1 - 16) / 2).rounded(), width: 16, height: 16), from: .zero,
                      operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
        }
        picture(KeyboardInputSources.current.flatMap(KeyboardInputSources.icon), in: keyboardRect, open: openOwn == .keyboard)
        label(helpTitle, in: helpRect, open: openOwn == .help, dimmed: help == nil)
        picture(ApplicationMenuController.classicIcon(for: front), in: appRect, open: openOwn == .app)
        // A divider, then the Mac's own menu-bar symbol: RetroMac's addition, not Copland's.
        NSColor(white: 0x99 / 255.0, alpha: 1).setFill()
        NSRect(x: revealRect.minX - 4, y: 5, width: 1, height: bounds.height - 12).fill()
        if let sym = NSImage(systemSymbolName: "menubar.arrow.up.rectangle", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .regular)) {
            let tinted = NSImage(size: sym.size, flipped: false) { r in
                sym.draw(in: r); NSColor(white: 0.2, alpha: 1).set(); r.fill(using: .sourceAtop); return true
            }
            let r = revealRect
            tinted.draw(in: NSRect(x: (r.midX - sym.size.width / 2).rounded(), y: ((bounds.height - 1 - sym.size.height) / 2).rounded(),
                                   width: sym.size.width, height: sym.size.height),
                        from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
    }

    // MARK: - Clicks

    private enum Hit { case own(Own), real(RealMenu), reveal }
    private func hit(_ p: NSPoint) -> Hit? {
        if revealRect.contains(p) { return .reveal }
        if appleRect.contains(p) { return .own(.apple) }
        if keyboardRect.contains(p) { return .own(.keyboard) }
        if helpRect.contains(p) { return .own(.help) }
        if appRect.contains(p) { return .own(.app) }
        return shownMenus.first { titleRect($0).contains(p) }.map { .real($0) }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    /// While one of RetroMac's menus is open the pointer moves to the next of them.
    override func mouseMoved(with event: NSEvent) {
        guard openOwn != nil, case .own(let o)? = hit(convert(event.locationInWindow, from: nil)) else { return }
        open(o)
    }

    override func mouseDown(with event: NSEvent) {
        switch hit(convert(event.locationInWindow, from: nil)) {
        case .own(let o)?:
            if openOwn == o { PlatinumMenuController.shared.dismissAll(); return }
            open(o)
        case .real(let m)?:
            if PlatinumMenuController.shared.isOpen { PlatinumMenuController.shared.dismissAll() }
            CoplandMenuBarController.shared.press(m)
        case .reveal?:
            PlatinumMenuController.shared.dismissAll()
            CoplandMenuBarController.shared.revealMac()
        case nil:
            PlatinumMenuController.shared.dismissAll()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard openOwn != nil else { return }
        if case .own(let o)? = hit(convert(event.locationInWindow, from: nil)), o != openOwn { return open(o) }
        PlatinumMenuController.shared.track(screenPoint: NSEvent.mouseLocation)
    }

    override func mouseUp(with event: NSEvent) {
        guard openOwn != nil else { return }
        _ = PlatinumMenuController.shared.release(screenPoint: NSEvent.mouseLocation)
    }

    func open(_ o: Own) {
        guard openOwn != o, let window else { return }
        let menus = PlatinumMenuController.shared
        if menus.isOpen { menus.dismissAll() }
        if o == .apple, NSEvent.modifierFlags.contains(.option) { CoplandMenuBarController.shared.pressApple(); return }
        let r: NSRect
        switch o {
        case .apple: r = appleRect
        case .keyboard: r = keyboardRect
        case .help: r = helpRect
        case .app: r = appRect
        }
        let anchor = window.convertToScreen(convert(NSRect(x: r.minX, y: 0, width: r.width, height: bounds.height), to: nil))
        switch o {
        case .apple: AppleMenuController.shared.popUp(below: anchor, in: window)
        case .keyboard:
            menus.ignoreClickWindow = window
            menus.show(keyboardItems(), below: anchor)
        case .help:
            menus.ignoreClickWindow = window
            menus.show(helpItems(), below: anchor)
        case .app:
            ApplicationMenuController.shared.openClassic(below: anchor, window: window, front: front)
        }
        guard menus.isOpen else { return }
        openOwn = o
        menus.onDismiss = { [weak self] in self?.openOwn = nil }
    }

    /// The Keyboard menu: every input source that can be chosen, the one in use ticked.
    private func keyboardItems() -> [PlatinumMenuItem] {
        let current = KeyboardInputSources.current.flatMap { KeyboardInputSources.string($0, kTISPropertyInputSourceID) }
        let rows = KeyboardInputSources.selectable.map { s in
            PlatinumMenuItem.action(KeyboardInputSources.name(s), icon: KeyboardInputSources.icon(s),
                                    ticked: KeyboardInputSources.string(s, kTISPropertyInputSourceID) == current) {
                TISSelectInputSource(s)
            }
        }
        return rows.isEmpty ? [.label("No Keyboards")] : rows
    }

    /// The front app's real Help menu, row for row, each pressing the real row.
    private func helpItems() -> [PlatinumMenuItem] {
        guard let element = help?.element else {
            return [.label("No Help Available")]
        }
        var ch: CFTypeRef?
        AXUIElementSetMessagingTimeout(element, 0.25)
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &ch) == .success,
              let menu = (ch as? [AXUIElement])?.first else { return [.label("No Help Available")] }
        var rows: CFTypeRef?
        AXUIElementCopyAttributeValue(menu, kAXChildrenAttribute as CFString, &rows)
        let items: [PlatinumMenuItem] = ((rows as? [AXUIElement]) ?? []).compactMap { row in
            var t: CFTypeRef?, e: CFTypeRef?, r: CFTypeRef?
            AXUIElementCopyAttributeValue(row, kAXRoleAttribute as CFString, &r)
            guard (r as? String) == kAXMenuItemRole as String else { return nil }   // the search field is macOS's own
            AXUIElementCopyAttributeValue(row, kAXTitleAttribute as CFString, &t)
            AXUIElementCopyAttributeValue(row, kAXEnabledAttribute as CFString, &e)
            let title = t as? String ?? ""
            if title.isEmpty { return .separator() }
            return .action(title, dimmed: (e as? Bool) == false) {
                DispatchQueue.global(qos: .userInitiated).async { AXUIElementPerformAction(row, kAXPressAction as CFString) }
            }
        }
        return items.isEmpty ? [.label("No Help Available")] : items
    }

    // MARK: - VoiceOver

    private var axParts: [AccessibleHotspot] = []
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .menuBar }
    override func accessibilityChildren() -> [Any]? {
        axParts = [AccessibleHotspot.make(in: self, label: "Apple menu", rect: appleRect, role: .menuBarItem) { [weak self] in self?.open(.apple) }]
            + shownMenus.map { m in
                AccessibleHotspot.make(in: self, label: m.title, rect: titleRect(m), role: .menuBarItem) { CoplandMenuBarController.shared.press(m) }
            }
            + [AccessibleHotspot.make(in: self, label: "Keyboard menu", rect: keyboardRect, role: .menuBarItem) { [weak self] in self?.open(.keyboard) },
               AccessibleHotspot.make(in: self, label: "Help", rect: helpRect, role: .menuBarItem) { [weak self] in self?.open(.help) },
               AccessibleHotspot.make(in: self, label: "Application menu, \(front?.localizedName ?? "")", rect: appRect, role: .menuBarItem) { [weak self] in
                   self?.open(.app)
               },
               AccessibleHotspot.make(in: self, label: "Show macOS menu bar", rect: revealRect, role: .menuBarItem) {
                   CoplandMenuBarController.shared.revealMac()
               }]
        return axParts
    }
}
