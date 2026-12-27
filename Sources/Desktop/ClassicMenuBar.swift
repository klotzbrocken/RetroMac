import AppKit
import ApplicationServices
import Carbon
import SkyLightBridge

/// Which classic Mac menu bar a theme draws over the Mac's, and what sits at its right end.
enum ClassicMenuBarProfile: Equatable {
    case system6, system7, copland, macOS9
    case cheetah, tiger, snowLeopard, mountainLion, mavericks
    /// Mac OS X · Luna: Cheetah's bar with the flag for the apple, in XP's blue.
    case luna
    /// Mac OS X · BeOS: Cheetah's bar in BeOS' grey, the Be word for the apple.
    case beos

    static func forTheme(id: String?) -> ClassicMenuBarProfile? {
        switch id {
        case "com.retromac.apple.system6": return .system6
        case "com.retromac.apple.system7-authentic": return .system7
        case "com.retromac.apple.copland": return .copland
        case "com.retromac.apple.macos9-authentic", "com.retromac.apple.macos9": return .macOS9
        case "com.retromac.apple.aqua-cheetah": return .cheetah
        case MacLuna.id: return .luna
        case MacBeOS.id: return .beos
        case "com.retromac.apple.tiger": return .tiger
        case "com.retromac.apple.snow-leopard": return .snowLeopard
        case "com.retromac.apple.mountain-lion": return .mountainLion
        case "com.retromac.apple.mavericks": return .mavericks
        default: return nil
        }
    }

    static var active: ClassicMenuBarProfile? { forTheme(id: ThemeManager.shared.activeTheme?.config.id) }

    /// The grey Platinum bar (Copland, Mac OS 8 and 9); else System 6 and 7's white one.
    var platinum: Bool { self == .copland || self == .macOS9 }
    /// Mac OS X: Lucida Grande, the blue selection, the clock at the right.
    var aqua: Bool { [.cheetah, .tiger, .snowLeopard, .mountainLion, .mavericks, .luna, .beos].contains(self) }

    /// The right end, left to right. System 6: nothing (MultiFinder's icon is not shown). System 7:
    /// the Help menu's balloon, then the Application menu's icon. Copland D11E4: the keyboard's
    /// flag, "Help" and the app's icon. Mac OS 9: the app's icon and name; Help is an ordinary
    /// title among the app's menus there.
    var parts: [ClassicMenuBarView.Part] {
        switch self {
        case .system6: return []
        case .system7: return [.balloon, .app]
        case .copland: return [.keyboard, .help, .app]
        case .macOS9: return [.clock, .appNamed]
        case .cheetah, .luna, .beos: return [.clock]   // Spotlight came with 10.4
        case .tiger: return [.wifi, .displays, .volume, .battery, .clock, .spotlight]   // the Displays menu, as Tiger's reference bar shows it
        case .snowLeopard: return [.wifi, .volume, .battery, .clock, .spotlight]
        case .mountainLion: return [.wifi, .battery, .volume, .clock, .spotlight, .notifications]
        case .mavericks: return [.wifi, .volume, .battery, .clock, .spotlight, .notifications]
        }
    }

    var statusMenuLook: RetroMenuLook {
        switch self {
        case .cheetah, .tiger: return .aqua
        case .luna: return .luna
        case .beos: return .be
        case .snowLeopard, .mountainLion, .mavericks: return .lion
        default: return .platinum
        }
    }

    func visibleParts(for status: MenuHardwareStatus) -> [ClassicMenuBarView.Part] {
        parts.filter { part in
            switch part {
            case .wifi: return status.wifiPowered != nil
            case .battery: return status.battery != nil
            case .volume: return status.volume != nil
            default: return true
            }
        }
    }

    /// The app's Help menu leaves the titles for the right end (System 7's balloon, Copland's Help).
    var movesHelpRight: Bool { parts.contains(.balloon) || parts.contains(.help) }
}

/// A classic Mac menu bar over the Mac's: the apple, the front app's real titles, read and pressed
/// through `RealMenuMirror` as Rhapsody's are (the Finder's while the desktop is in front, which
/// the desktop is), and the profile's right end. It covers the whole bar, the Mac's status items
/// too (Maik, 9 December 2026); the button at its right end puts it away until the pointer has
/// left the menu bar, so the clock, Control Center and the rest are one click away. Without
/// Accessibility, for an app without menus, on a full-screen Space and when a title would run
/// under the right end, the bar steps aside for the Mac's.
final class ClassicMenuBarController {
    static let shared = ClassicMenuBarController()
    private var bar: NSPanel?
    private let mirror = RealMenuMirror("classicbar")
    private var observers: [NSObjectProtocol] = []
    private var inputObserver: NSObjectProtocol?
    private var displayObserver: NSObjectProtocol?
    /// The app whose menus the bar shows: the front app, or the Finder for the desktop.
    private(set) var menuPID: pid_t?
    /// The Mac's bar is shown on request: the bar stays away until the pointer has left it.
    private(set) var revealed = false
    private var revealTimer: Timer?
    private var clockTimer: Timer?
    /// macOS hides its menu bar automatically (the user's own setting): the bar comes and goes
    /// the way the Mac's does, down while the pointer is at the top or a menu is open, instead of
    /// covering the top of full-height windows for good (found beside CopyCat).
    private var autoHides = false
    private var autoHideDown = false
    private var autoHideTimer: Timer?
    /// The localized names of the Help menu: the Finder's last title, and English.
    private(set) var helpTitles: Set<String> = ["Help"]
    /// The menus last read, kept to split again when the profile changes.
    private var lastMenus: [RealMenu] = []

    var barView: ClassicMenuBarView? { bar?.contentView as? ClassicMenuBarView }
    /// Mavericks with separate Spaces: the bars of the other displays, by display UUID.
    private var otherBars: [String: NSPanel] = [:]
    private var bars: [NSPanel] { [bar].compactMap { $0 } + otherBars.values }
    private var views: [ClassicMenuBarView] { bars.compactMap { $0.contentView as? ClassicMenuBarView } }
    /// The display whose bar is the active one; the others are dimmed.
    private static var activeDisplay: String? { skb_copy_active_menu_bar_display() as String? }
    /// Each bar drawn again.
    func redraw() { views.forEach { $0.needsDisplay = true } }

    /// Whether RetroMac draws the theme's menu bar over the Mac's.
    static var wanted: Bool {
        AppSettings.shared.dockEnabled && !AppSettings.shared.dockOnly && !AppSettings.shared.hideMenuBar
            && AppSettings.shared.themeMenuBar && ClassicMenuBarProfile.active != nil
    }

    func update() {
        guard Self.wanted else { hide(); return }
        show()
        SETIController.shared.updateTelescope()
    }

    func hide() {
        observers.forEach(NotificationCenter.default.removeObserver); observers = []
        if let o = inputObserver { DistributedNotificationCenter.default().removeObserver(o); inputObserver = nil }
        mirror.stop()
        revealTimer?.invalidate(); revealTimer = nil; revealed = false
        clockTimer?.invalidate(); clockTimer = nil
        autoHideTimer?.invalidate(); autoHideTimer = nil; autoHides = false
        if let displayObserver { NSWorkspace.shared.notificationCenter.removeObserver(displayObserver) }
        displayObserver = nil
        otherBars.values.forEach { $0.orderOut(nil) }; otherBars = [:]
        if bar?.isVisible == true, PlatinumMenuController.shared.isOpen { PlatinumMenuController.shared.dismissAll() }
        bar?.orderOut(nil); bar = nil
        menuPID = nil
    }

    private static func makeBar() -> TopEdgePanel {
        let b = TopEdgePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        b.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)   // over the Mac's menu bar and the apple cover
        b.isOpaque = true; b.hasShadow = false; b.hidesOnDeactivate = false
        b.acceptsMouseMovedEvents = true
        b.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]   // transient: Mission Control leaves it out, its Spaces row in view
        b.title = "Menu Bar"   // what VoiceOver calls it
        b.contentView = ClassicMenuBarView(frame: .zero)
        return b
    }

    private func show() {
        if bar == nil {
            bar = Self.makeBar()
            // Another display has become the active one (macOS posts it, no header names it).
            displayObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSNotification.Name("NSWorkspaceActiveDisplayDidChangeNotification"), object: nil, queue: .main) { [weak self] _ in
                if MavericksLook.spansDisplays { self?.followFront() }
            }
            observers = [
                NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                    self?.followAutoHide(); self?.layout(); self?.followFront()
                },
            ]
            inputObserver = DistributedNotificationCenter.default().addObserver(
                forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil, queue: .main) { [weak self] _ in
                self?.redraw()
            }
            mirror.openChanged = { [weak self] slot in self?.views.forEach { $0.realOpen = $0.dimmed ? nil : slot } }
            mirror.start { [weak self] in self?.followFront() }
            clockTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
                if ClassicMenuBarProfile.active?.parts.contains(.clock) == true { self?.redraw() }
            }
            if let finder = Self.finder?.processIdentifier {
                mirror.read(pid: finder) { [weak self] menus in
                    if let last = menus.last?.title, self?.helpTitles.insert(last).inserted == true { self?.followFront() }
                }
            }
        }
        followAutoHide()
        layout()
        // Another classic theme: the same menus, split and drawn for it.
        if let pid = menuPID, !lastMenus.isEmpty { show(lastMenus, of: pid) }
        followFront()
    }

    private func layout() {
        guard let bar, let screen = NSScreen.screens.first else { return }
        place(bar, on: screen)
        // The other displays' bars: made for a display that came, taken away with one that went.
        let others = MavericksLook.spansDisplays ? NSScreen.screens.dropFirst().compactMap { s in s.displayUUID.map { ($0, s) } } : []
        for (id, panel) in otherBars where !others.contains(where: { $0.0 == id }) {
            panel.orderOut(nil); otherBars[id] = nil
        }
        for (id, s) in others {
            let panel = otherBars[id] ?? Self.makeBar()
            otherBars[id] = panel
            place(panel, on: s)
        }
        redraw()
        if bar.isVisible, others.isEmpty, barView?.overflows == true { setBar(false) }
    }

    private func place(_ bar: NSPanel, on screen: NSScreen) {
        let h = ThemeManager.macMenuBarCover(on: screen)
        let frame = NSRect(x: screen.frame.minX, y: screen.frame.maxY - h, width: screen.frame.width, height: h)
        if bar.frame != frame { bar.setFrame(frame, display: true) }
    }

    static var finder: NSRunningApplication? {
        NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == "com.apple.finder" }
    }

    /// The desktop shows the Finder's menus, any other app its own; RetroMac's other windows and a
    /// full-screen Space get the Mac's bar.
    func followFront() {
        guard bar != nil, !revealed else { return }
        let key = NSApp.keyWindow
        // One of Copland's own windows is in front: the theme's File menu, for the Finder.
        if CoplandMenus.owns(key) {
            menuPID = Self.finder?.processIdentifier
            lastMenus = []
            barView?.appMenus = []; barView?.help = nil; barView?.ownTitles = CoplandMenus.titles
            return setBar(true)
        }
        let every = MavericksLook.spansDisplays
        mirror.follow(ownDesktopKey: key == nil || bars.contains { $0 === key }, everyDisplay: every) { [weak self] shown in
            guard let self else { return }
            switch shown {
            case .desktop:
                guard let finder = Self.finder?.processIdentifier else { return self.setBar(false) }
                self.mirror.read(pid: finder, everyDisplay: every) { [weak self] menus in
                    guard let self, self.bar != nil else { return }
                    if menus.isEmpty { return self.setBar(false) }
                    self.show(menus, of: finder)
                }
            case .menus(let menus):
                if let pid = RealMenuMirror.menuApp?.processIdentifier { self.show(menus, of: pid) }
            case .macBar: self.setBar(false)
            }
        }
    }

    private func show(_ menus: [RealMenu], of pid: pid_t) {
        guard !revealed else { return }
        menuPID = pid
        lastMenus = menus
        let split = ClassicMenuBarProfile.active?.movesHelpRight == true ? Self.split(menus, helpTitles: helpTitles) : (titles: menus, help: nil)
        for v in views {
            v.ownTitles = []
            v.appMenus = split.titles
            v.help = split.help
        }
        setBar(true)
    }

    /// The Help menu moves to the right end: it is the last title, under the system's name for
    /// Help; the rest stay where the app puts them.
    static func split(_ menus: [RealMenu], helpTitles: Set<String>) -> (titles: [RealMenu], help: RealMenu?) {
        guard let last = menus.last, helpTitles.contains(last.title) else { return (menus, nil) }
        return (Array(menus.dropLast()), last)
    }

    /// Reads the setting again (switching it changes the screen's usable area, which brings
    /// this) and follows the pointer while it is on.
    private func followAutoHide() {
        autoHides = SystemUIHelper.isMenuBarAutoHidden()
        guard autoHides else { autoHideTimer?.invalidate(); autoHideTimer = nil; autoHideDown = false; return }
        guard autoHideTimer == nil else { return }
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self, let first = NSScreen.screens.first else { return }
            let p = NSEvent.mouseLocation
            let screen = MavericksLook.spansDisplays ? NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } ?? first : first
            let down = RainbowAppleController.barRevealed(
                was: self.autoHideDown, pointerY: p.x >= screen.frame.minX && p.x <= screen.frame.maxX ? p.y : -.greatestFiniteMagnitude,
                screenTop: screen.frame.maxY, barHeight: 22,
                menuOpen: self.autoHideDown && (PlatinumMenuController.shared.isOpen || Self.menuUp()))
            guard down != self.autoHideDown else { return }
            self.autoHideDown = down
            if down { self.followFront() } else { self.setBar(false) }
        }
        RunLoop.main.add(t, forMode: .common)
        autoHideTimer = t
    }

    private func setBar(_ up: Bool) {
        guard let bar else { return }
        let up = up && (!autoHides || autoHideDown)
        let every = MavericksLook.spansDisplays
        let active = every ? Self.activeDisplay : nil
        for panel in bars {
            guard let view = panel.contentView as? ClassicMenuBarView else { continue }
            let id = panel === bar ? NSScreen.screens.first?.displayUUID : otherBars.first { $0.value === panel }?.key
            view.dimmed = Self.dims(id, active: active)
            // A click on a dimmed bar goes through to the Mac's, which makes that display the active
            // one and drops the menu itself: no other app can ask for that.
            // shortcut: the right end's items lie elsewhere on the Mac's bar, so that first click may
            // meet another of them; split the bar in two windows if it matters.
            panel.ignoresMouseEvents = view.dimmed
            let full = every && id.map { skb_display_shows_fullscreen_space($0 as CFString) } ?? false
            // With the Mac's bar hiding itself, only the display the pointer is on shows its own.
            let here = !every || !autoHides || NSMouseInRect(NSEvent.mouseLocation, panel.frame.insetBy(dx: 0, dy: -2), false)
            if up, !full, here, !view.overflows { panel.orderFrontRegardless(); view.needsDisplay = true } else {
                if panel.isVisible, !view.dimmed, PlatinumMenuController.shared.isOpen { PlatinumMenuController.shared.dismissAll() }
                panel.orderOut(nil)
            }
        }
    }

    /// Whether the bar of display `id` is drawn dimmed: another one is the active.
    static func dims(_ id: String?, active: String?) -> Bool {
        guard let id, let active else { return false }
        return id.caseInsensitiveCompare(active) != .orderedSame
    }

    // MARK: - Pressing

    func pressApple() {
        guard AXIsProcessTrusted() else { return }
        var app = RealMenuMirror.menuApp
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
        guard let bar = bars.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }) ?? bar else { return }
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

final class ClassicMenuBarView: NSView {
    /// What can sit at the right end.
    enum Part: Equatable { case keyboard, help, balloon, app, appNamed, displays, clock, spotlight, wifi, volume, battery, notifications, seti }
    /// RetroMac's own menus on the bar: the apple and the right end's.
    enum Own: Equatable { case apple, title(Int), part(Part) }
    private(set) var openOwn: Own? { didSet { needsDisplay = true } }
    var appMenus: [RealMenu] = [] { didSet { needsDisplay = true } }
    /// RetroMac's own titles in the place of an app's (Copland's File menu).
    var ownTitles: [String] = [] { didSet { if ownTitles != oldValue { needsDisplay = true } } }
    var help: RealMenu? { didSet { needsDisplay = true } }
    /// The real menu bar slot whose menu is open (0 the Apple menu), drawn selected.
    var realOpen: Int? { didSet { if realOpen != oldValue { needsDisplay = true } } }
    /// Another display has the active bar (10.9): what stands on this one is faint.
    var dimmed = false { didSet { if dimmed != oldValue { needsDisplay = true } } }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var profile: ClassicMenuBarProfile { ClassicMenuBarProfile.active ?? .copland }
    private var luna: Bool { profile == .luna }
    private var be: Bool { profile == .beos }
    private var font: NSFont { be ? BeLook.font(14) : luna ? MacLuna.font(14) : profile.aqua ? PlatinumMenuController.aquaFont : PlatinumMenuController.font }
    /// Mac OS X sets the application menu's title in bold.
    private var boldFont: NSFont { be ? BeLook.font(14, bold: true) : luna ? MacLuna.font(14, bold: true) : NSFont(name: "LucidaGrande-Bold", size: 14) ?? .boldSystemFont(ofSize: 14) }
    private func width(_ s: String, _ f: NSFont? = nil) -> CGFloat { ceil(s.size(withAttributes: [.font: f ?? font]).width) }

    /// The clock as the menu bar shows it, the day and the time ("Mon 4:08 PM").
    private static let clockFormat: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("EEEjmm")
        return f
    }()
    private var clockText: String {
        if profile == .macOS9 || be { return DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .short) }
        return Self.clockFormat.string(from: Date())
    }
    private var appleWidth: CGFloat { luna ? MacLuna.flagWidth : 34 }
    private let helpTitle = "Help"

    private var notch: ClosedRange<CGFloat>? {
        guard let screen = window?.screen ?? NSScreen.screens.first,
              let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea, l.width > 0, r.width > 0 else { return nil }
        return l.width...(screen.frame.width - r.width)
    }

    private var front: NSRunningApplication? {
        guard let pid = ClassicMenuBarController.shared.menuPID else { return nil }
        return NSRunningApplication(processIdentifier: pid)
    }

    // MARK: - Layout

    private var barH: CGFloat { bounds.height - (profile.platinum ? 2 : 1) }

    /// RetroMac's addition at the right end: shows the Mac's own bar.
    private var revealRect: NSRect {
        var end = bounds.width - 6
        if let n = notch, end > n.lowerBound, end - 22 < n.upperBound { end = n.lowerBound - 6 }
        return NSRect(x: end - 22, y: 0, width: 22, height: barH)
    }

    /// The application menu's name, shortened past 180 pt (Mac OS 9 showed it whole; today's names run longer).
    private var appName: String {
        let full = front?.localizedName ?? ""
        guard width(full) > 180 else { return full }
        var name = full
        while !name.isEmpty, width(name + "\u{2026}") > 180 { name.removeLast() }
        return name + "\u{2026}"
    }

    private func partWidth(_ p: Part) -> CGFloat {
        switch p {
        case .keyboard, .app, .seti: return 24
        case .balloon: return 28
        case .help: return width(helpTitle) + 12
        case .appNamed: return 8 + 16 + 6 + width(appName) + 10
        case .clock: return width(clockText) + 12
        case .spotlight, .displays, .wifi, .volume, .battery, .notifications: return 26
        }
    }

    /// The right end, right to left from the button, 8 pt apart (the guest's 7 to 9 px). It ends
    /// before the notch when it would run under it.
    var partRects: [(Part, NSRect)] {
        let parts = (SETIController.shared.telescopeInOwnBar ? [.seti] : [])   // RetroMac's extra, left of the system's
            + (profile.aqua && profile != .cheetah && !luna && !be ? profile.visibleParts(for: MenuHardwareStatus.current) : profile.parts)
        let total = parts.map(partWidth).reduce(0, +) + CGFloat(max(0, parts.count - 1)) * 8
        var end = revealRect.minX - 9
        if let n = notch, end > n.lowerBound, end - total < n.upperBound { end = n.lowerBound - 8 }
        var out: [(Part, NSRect)] = []
        for p in parts.reversed() {
            let w = partWidth(p)
            out.insert((p, NSRect(x: end - w, y: 0, width: w, height: barH)), at: 0)
            end -= w + 8
        }
        return out
    }
    private func rect(_ p: Part) -> NSRect? { partRects.first { $0.0 == p }?.1 }
    private var rightStart: CGFloat { partRects.first?.1.minX ?? revealRect.minX - 4 }
    private var appleRect: NSRect { NSRect(x: 0, y: 0, width: appleWidth, height: luna ? bounds.height : barH) }

    /// The titles that fit left of the right end.
    private var shownMenus: [RealMenu] { appMenus.filter { (luna ? titleRect($0) : $0.frame).maxX <= rightStart - 4 } }
    /// A title would run under the right end (on a notched display the Mac puts the last ones right
    /// of the notch): the bar steps aside, as a menu must stay reachable.
    var overflows: Bool { shownMenus.count < appMenus.count }
    private func titleRect(_ m: RealMenu) -> NSRect { luna ? lunaRects[m.slot] ?? .zero : NSRect(x: m.frame.minX, y: 0, width: m.frame.width, height: barH) }

    /// The flag is wider than the Mac's apple: the titles move over until they have caught up with
    /// where the Mac has them, and past the notch where there is one.
    private var lunaRects: [Int: NSRect] {
        var x = appleWidth + 7
        var out: [Int: NSRect] = [:]
        for m in appMenus {
            var r = NSRect(x: max(x, m.frame.minX), y: 0, width: width(m.title, m.slot == 1 ? boldFont : nil) + 14, height: barH)
            r.size.width = max(r.width, m.frame.maxX - r.minX)
            if let n = notch, r.maxX > n.lowerBound, r.minX < n.upperBound { r.origin.x = n.upperBound }
            out[m.slot] = r
            x = r.maxX
        }
        return out
    }
    /// The light blue field: the clock and the button beside it, to the end of the bar.
    private var clockField: NSRect {
        let x = (rect(.clock)?.minX ?? revealRect.minX) - 8
        return NSRect(x: x, y: 0, width: bounds.width - x, height: bounds.height)
    }

    /// Next to the apple, 7 pt each side of the word.
    var ownTitleRects: [NSRect] {
        var x = appleWidth
        return ownTitles.map { let w = width($0) + 14; defer { x += w }; return NSRect(x: x, y: 0, width: w, height: barH) }
    }

    // MARK: - Drawing

    /// The selected title: inverted on the white bars, Platinum's blue on Mac OS 9 (black at 256
    /// colours), Aqua's blue gradient on Mac OS X.
    private func select(_ r: NSRect) {
        if be { BeLook.selection.setFill(); r.fill(); return }
        if luna { MacLuna.rgb(0x08329B, 0.75).setFill(); r.fill(using: .sourceOver); return }
        if profile.aqua, let dark = AquaDark.current { dark.drawSelection(r, flipped: true); return }
        if profile.aqua {
            NSGradient(starting: NSColor(srgbRed: 0.39, green: 0.6, blue: 0.95, alpha: 1),
                       ending: NSColor(srgbRed: 0.1, green: 0.36, blue: 0.85, alpha: 1))?.draw(in: r, angle: 90)
            return
        }
        (profile == .macOS9 && !Mac256.active ? NSColor(srgbRed: 0.2, green: 0.4, blue: 0.8, alpha: 1) : .black).setFill()
        r.fill()
    }

    /// Measured off Stephen Hackett's screenshots (docs/reference/menueleisten/M06), as greys:
    /// the wallpaper tints the bars of 10.5 and later, which RetroMac draws opaque over the Mac's.
    private func drawAquaBar() {
        if be {
            let h = bounds.height, w = bounds.width
            BeLook.face.setFill(); bounds.fill()
            NSColor.white.setFill(); NSRect(x: 0, y: 0, width: w, height: 1).fill()
            BeLook.shade.setFill(); NSRect(x: 0, y: h - 2, width: w, height: 1).fill()
            BeLook.line.setFill(); NSRect(x: 0, y: h - 1, width: w, height: 1).fill()
            return
        }
        if luna {
            MacLuna.draw(MacLuna.menuBar, in: bounds, flipped: true)
            let f = clockField
            MacLuna.drawClockField(from: f.minX, to: f.maxX, height: f.height)
            if openOwn == .part(.clock) { NSColor(white: 0, alpha: 0.18).setFill(); f.fill(using: .sourceOver) }
            return
        }
        if let dark = AquaDark.current { dark.drawMenuBar(bounds); return }
        let w = bounds.width, h = bounds.height
        func grey(_ v: Int) -> NSColor { NSColor(white: CGFloat(v) / 255, alpha: 1) }
        if profile == .cheetah {
            let stripes = [0xE9, 0xFA, 0xFF, 0xFA]   // 10.0's pinstripes, four rows to the period
            for y in 0..<Int(h) { grey(stripes[y % 4]).setFill(); NSRect(x: 0, y: CGFloat(y), width: w, height: 1).fill() }
            grey(0xD4).setFill(); NSRect(x: 0, y: h - 2, width: w, height: 1).fill()
            grey(0x75).setFill(); NSRect(x: 0, y: h - 1, width: w, height: 1).fill()
            return
        }
        let stops: [(Int, CGFloat)], line: Int
        switch profile {
        case .tiger:        stops = [(0xFF, 0), (0xF3, 0.3), (0xF3, 0.48), (0xE8, 0.53), (0xF3, 0.68), (0xFF, 0.88), (0xFF, 1)]; line = 0xBD
        case .snowLeopard:  stops = [(0xE9, 0), (0xD0, 0.05), (0x98, 1)]; line = 0x3A
        case .mountainLion: stops = [(0xEA, 0), (0xDC, 0.05), (0x92, 1)]; line = 0x30
        default:            stops = [(0xFF, 0), (0xFF, 0.2), (0xD0, 1)]; line = 0x9A   // Mavericks
        }
        var locations = stops.map { $0.1 }
        NSGradient(colors: stops.map { grey($0.0) }, atLocations: &locations, colorSpace: .sRGB)?
            .draw(in: NSRect(x: 0, y: 0, width: w, height: h - 1), angle: 90)
        grey(line).setFill(); NSRect(x: 0, y: h - 1, width: w, height: 1).fill()
        // 10.5 to 10.9's bar is translucent: it takes the hue of the wallpaper under it and keeps
        // its own brightness. Measured on the M06 shots as bar = grey + k · (wallpaper − its luma),
        // k steady from the second row to the rule: Snow Leopard 0.46, Mountain Lion 0.55,
        // Mavericks 0.50 (the top row less, as near white the hue clips). Exactly the "color" blend
        // at that alpha. The wallpaper's colour across the bar as CopyCat samples it.
        let k: CGFloat
        switch profile {
        case .snowLeopard: k = 0.46
        case .mountainLion: k = 0.55
        case .mavericks: k = 0.50
        default: return
        }
        guard let screen = window?.screen, let strip = MenuBarWallpaperTint.strip(for: screen),
              let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.setBlendMode(.color)
        ctx.setAlpha(k)
        ctx.interpolationQuality = .high
        ctx.draw(strip, in: bounds)
        ctx.restoreGState()
    }

    override func draw(_ dirtyRect: NSRect) {
        if profile.aqua {
            drawAquaBar()
        } else if profile.platinum {
            // Measured off the D11E4 guest: a white top line, flat #DDDDDD, a #999999 line over the black rule.
            NSColor(white: 0xDD / 255.0, alpha: 1).setFill(); bounds.fill()
            NSColor.white.setFill(); NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
            NSColor(white: 0x99 / 255.0, alpha: 1).setFill(); NSRect(x: 0, y: bounds.height - 2, width: bounds.width, height: 1).fill()
        } else {
            // System 6 and 7: white, one black line along the bottom.
            NSColor.white.setFill(); bounds.fill()
        }
        if !profile.aqua { NSColor.black.setFill(); NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill() }
        // The bar itself stays solid, or the Mac's own would show through it.
        let faded = dimmed ? NSGraphicsContext.current?.cgContext : nil
        faded?.setAlpha(0.45)
        faded?.beginTransparencyLayer(auxiliaryInfo: nil)
        defer { faded?.endTransparencyLayer() }

        let appleOpen = realOpen == 0 || openOwn == .apple
        if luna { MacLuna.drawFlag(height: bounds.height, open: appleOpen) } else if appleOpen { select(appleRect) }
        let apple = profile == .system6 ? RainbowAppleController.shared.monoApple() : RainbowAppleController.shared.appleImage()
        let ah: CGFloat = 16, aw = ah * apple.size.width / max(1, apple.size.height)
        let appleImg = appleOpen && profile == .system6 ? apple.tinted(.white) : apple
        if be { BeLook.mark(x: 9, midY: barH / 2, height: 12, flipped: true) }
        if !luna, !be { appleImg.draw(in: NSRect(x: 10, y: ((barH - ah) / 2).rounded(), width: aw, height: ah), from: .zero,
                      operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil) }
        let dark = profile.aqua ? AquaDark.current : nil
        let ink = luna ? .white : dark?.color(\.text) ?? .black
        func label(_ s: String, in r: NSRect, open: Bool, dimmed: Bool = false, at x: CGFloat? = nil, fill: Bool = true, font f: NSFont? = nil) {
            let f = f ?? font
            if open && fill { select(r) }
            let colour: NSColor = open ? .white : dimmed ? NSColor(white: 0x88 / 255.0, alpha: 1) : ink
            s.draw(at: NSPoint(x: x ?? r.minX + ((r.width - width(s, f)) / 2).rounded(), y: ((barH - (f.ascender - f.descender)) / 2).rounded()),
                   withAttributes: [.font: f, .foregroundColor: colour].merging(luna ? [.shadow: MacLuna.textShadow] : [:]) { a, _ in a })
        }
        for (i, r) in ownTitleRects.enumerated() { label(ownTitles[i], in: r, open: openOwn == .title(i)) }
        for m in shownMenus {
            label(m.title, in: titleRect(m), open: realOpen == m.slot, font: profile.aqua && m.slot == 1 ? boldFont : nil)
        }
        func picture(_ img: NSImage?, in r: NSRect, open: Bool, x: CGFloat? = nil) {
            if open { select(r) }
            img?.draw(in: NSRect(x: x ?? r.midX - 8, y: ((barH - 16) / 2).rounded(), width: img.map { 16 * $0.size.width / max(1, $0.size.height) } ?? 16, height: 16),
                      from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
        }
        for (part, r) in partRects {
            let open = openOwn == .part(part)
            switch part {
            case .keyboard: picture(KeyboardInputSources.current.flatMap(KeyboardInputSources.icon), in: r, open: open)
            case .seti:
                if open { select(r) }
                // Aqua's bars tint it like their own glyphs (white while open); the classic bars show it in colour.
                let img = SETIController.telescopeImage(ink: profile.aqua ? (open ? .white : ink) : nil)
                img.draw(in: NSRect(x: (r.midX - img.size.width / 2).rounded(), y: ((barH - img.size.height) / 2).rounded(), width: img.size.width, height: img.size.height),
                         from: .zero, operation: .sourceOver, fraction: SETIController.shared.telescopeDimmed ? 0.25 : 1, respectFlipped: true,
                         hints: [.interpolation: NSImageInterpolation.none])
            case .help: label(helpTitle, in: r, open: open, dimmed: help == nil)
            case .balloon: picture(ApplicationMenuController.balloonImage(), in: r, open: open, x: r.midX - 9)
            case .app: picture(ApplicationMenuController.classicIcon(for: front), in: r, open: open)
            case .appNamed:
                picture(ApplicationMenuController.classicIcon(for: front), in: r, open: open, x: r.minX + 8)
                label(appName, in: r, open: open, at: r.minX + 8 + 16 + 6, fill: false)   // the picture filled the selection
            case .battery:
                if open { select(r) }
                let image = MenuHardwareStatus.current.aquaBattery(ink: open ? .white : ink)
                image.draw(at: NSPoint(x: (r.midX - image.size.width / 2).rounded(), y: ((barH - image.size.height) / 2).rounded()),
                           from: .zero, operation: .sourceOver, fraction: 1)
            case .wifi, .volume, .notifications:
                let status = MenuHardwareStatus.current
                let symbol: String
                switch part {
                case .wifi: symbol = status.wifiConnected ? "wifi" : (status.wifiPowered == true ? "wifi.exclamationmark" : "wifi.slash")
                case .volume: symbol = status.speakerGlyph
                default: symbol = "list.bullet"
                }
                if open { select(r) }
                let artwork = part == .wifi && status.wifiConnected
                    ? NSImage(systemSymbolName: symbol, variableValue: status.wifiStrength, accessibilityDescription: nil)
                    : NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
                if let image = artwork?
                    .withSymbolConfiguration(.init(pointSize: 13, weight: .medium))?.tinted(open ? .white : ink) {
                    let rect = NSRect(x: r.midX - image.size.width / 2, y: (barH - image.size.height) / 2,
                                      width: image.size.width, height: image.size.height)
                    image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                }
            case .displays: drawDisplays(in: r, open: open)
            case .clock: label(clockText, in: r, open: open, fill: !luna)   // its whole field darkens
            case .spotlight:
                // Tiger's blue disc; from 10.5 a plain black glass.
                let glass = profile == .tiger ? SpotlightMenuController.magnifier
                    : NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)?
                        .withSymbolConfiguration(.init(pointSize: 13, weight: .semibold))?.tinted(open ? .white : ink)
                picture(glass, in: r, open: open)
            }
        }
        // A divider, then RetroMac's icon, as in the Mac's bar and on the floating button: RetroMac's addition, not the era's.
        (dark?.color(\.rule) ?? NSColor(white: profile.platinum || profile.aqua ? 0x99 / 255.0 : 0, alpha: 1)).setFill()
        if !luna { NSRect(x: revealRect.minX - 4, y: 5, width: 1, height: barH - 10).fill() }
        if let sym = (NSApp.delegate as? AppDelegate)?.menuBarIconImage(size: NSSize(width: 18, height: 18)) {
            let tinted = sym.tinted(luna ? .white : dark?.color(\.textSecondary) ?? NSColor(white: 0.2, alpha: 1))
            let r = revealRect
            tinted.draw(in: NSRect(x: (r.midX - sym.size.width / 2).rounded(), y: ((barH - sym.size.height) / 2).rounded(),
                                   width: sym.size.width, height: sym.size.height),
                        from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
    }

    /// Tiger's Displays menu, pixel for pixel from the 10.4 bar: a white case with a dark rim, the
    /// dark screen in it and the notch cut from its bottom.
    private static let displaysPixels = [
        "a################a",
        "#wwwwwwwwwwwwwwww#",
        "#wcsssssssssssscw#",
        "#wsffffffffffffsw#",
        "#wsffffffffffffsw#",
        "#wsffffffffffffsw#",
        "#wsffffffffffffsw#",
        "#wsffffffffffffsw#",
        "#wsffffffffffffsw#",
        "#wcsssssssssssscw#",
        "#wwwwwwwwwwwwwwww#",
        "#wwa##########aww#",
        "#ww#..........#ww#",
        "#ww#..........#ww#",
        "a##a..........a##a",
    ]
    private func drawDisplays(in r: NSRect, open: Bool) {
        if open { select(r) }
        let rows = Self.displaysPixels
        let x0 = (r.midX - 9).rounded(), y0 = ((barH - CGFloat(rows.count)) / 2).rounded()
        for (y, row) in rows.enumerated() {
            for (x, c) in row.enumerated() {
                let colour: NSColor
                switch c {
                case "#": colour = open ? .white : NSColor(white: 0x4C / 255.0, alpha: 1)
                case "a": colour = open ? NSColor(white: 1, alpha: 0.5) : NSColor(white: 0x4C / 255.0, alpha: 0.5)   // the rim's softened corners
                case "w": colour = open ? .clear : .white
                case "s": colour = NSColor(white: 0x2D / 255.0, alpha: 1)
                case "c": colour = NSColor(white: 0x73 / 255.0, alpha: 1)
                case "f": colour = NSColor(white: 0x37 / 255.0, alpha: 1)
                default: continue
                }
                colour.setFill()
                NSRect(x: x0 + CGFloat(x), y: y0 + CGFloat(y), width: 1, height: 1).fill(using: .sourceOver)
            }
        }
    }

    // MARK: - Clicks

    private enum Hit { case own(Own), real(RealMenu), reveal }
    private func hit(_ p: NSPoint) -> Hit? {
        if revealRect.contains(p) { return .reveal }
        if appleRect.contains(p) { return .own(.apple) }
        if let i = ownTitleRects.firstIndex(where: { $0.contains(p) }) { return .own(.title(i)) }
        if let part = partRects.first(where: { $0.1.contains(p) })?.0 { return .own(.part(part)) }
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
            ClassicMenuBarController.shared.press(m)
        case .reveal?:
            PlatinumMenuController.shared.dismissAll()
            ClassicMenuBarController.shared.revealMac()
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
        if o == .apple, NSEvent.modifierFlags.contains(.option) { ClassicMenuBarController.shared.pressApple(); return }
        let r: NSRect
        switch o {
        case .apple: r = appleRect
        case .title(let i): guard ownTitleRects.indices.contains(i) else { return }; r = ownTitleRects[i]
        case .part(let p): guard let pr = rect(p) else { return }; r = pr
        }
        let anchor = window.convertToScreen(convert(NSRect(x: r.minX, y: 0, width: r.width, height: bounds.height), to: nil))
        menus.ignoreClickWindow = window
        switch o {
        case .apple:
            if profile == .system6 { menus.show(AppleMenuController.shared.system6Items(), below: anchor) }
            else { AppleMenuController.shared.popUp(below: anchor, in: window) }
        case .title: menus.show(CoplandMenus.items(), below: anchor)
        case .part(.keyboard): menus.show(keyboardItems(), below: anchor)
        case .part(.help): menus.show(helpItems(), below: anchor)
        case .part(.balloon):
            // System 7's Help menu: the balloon rows it always had, then the app's own help.
            menus.show([.action("About Balloon Help\u{2026}", dimmed: true) {}, .action("Show Balloons", dimmed: true) {}, .separator()]
                       + helpItems(), below: anchor)
        case .part(.clock):
            let date = DateFormatter.localizedString(from: Date(), dateStyle: .full, timeStyle: .none)
            menus.show([.label(date), .separator(), .action("Open Date & Time\u{2026}") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.Date-Time-Settings.extension") { NSWorkspace.shared.open(url) }
            }], below: anchor, look: profile.statusMenuLook)
        case .part(.wifi), .part(.battery):
            let wifi = o == .part(.wifi)
            let status = MenuHardwareStatus.current
            let name = wifi ? (profile == .tiger || profile == .snowLeopard ? "AirPort" : "Wi-Fi") : "Battery"
            let detail = wifi ? name + " — " + status.wifiLabel : status.batteryLabel
            menus.show([.label(detail), .separator(), .action("Open " + name + " Settings…") {
                let pane = wifi ? "wifi-settings.extension" : "Battery-Settings.extension"
                if let url = URL(string: "x-apple.systempreferences:com.apple." + pane) { NSWorkspace.shared.open(url) }
            }], below: anchor, look: profile.statusMenuLook)
        case .part(.volume):
            // The same click that just closed it does not open it again.
            guard NSApp.currentEvent?.timestamp != AquaVolumeMenu.shared.closedBy else { return }
            AquaVolumeMenu.shared.show(below: anchor, lion: profile.statusMenuLook == .lion) { [weak self] in
                self?.openOwn = nil
                MenuHardwareStatus.invalidate()
                self?.needsDisplay = true
            }
            openOwn = o
            return
        case .part(.notifications):
            ClassicMenuBarController.shared.revealMac()
            Self.openNotifications()
        case .part(.displays):
            // Tiger listed the resolutions; the screen's own one, then the way to change it.
            let size = (window.screen ?? NSScreen.main).map { "\(Int($0.frame.width)) \u{00D7} \(Int($0.frame.height))" } ?? ""
            menus.show([.label(size), .separator(), .action("Open Displays Preferences\u{2026}") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") { NSWorkspace.shared.open(url) }
            }], below: anchor, look: profile.statusMenuLook)
        case .part(.spotlight):
            SpotlightMenuController.shared.show(below: anchor)   // its own panel, closed by itself
        case .part(.seti):
            SETIController.shared.telescopeMenu(below: anchor, window: window, look: profile.aqua ? profile.statusMenuLook : .platinum)
        case .part(.app), .part(.appNamed):
            ApplicationMenuController.shared.openClassic(below: anchor, window: window, front: front)
        }
        guard menus.isOpen else { return }
        openOwn = o
        menus.onDismiss = { [weak self] in self?.openOwn = nil }
    }

    /// The host clock opens Notification Center. If the host changes its AX
    /// identifier the user still has the revealed native bar under the pointer.
    private static func openNotifications() {
        DispatchQueue.global(qos: .userInitiated).async {
            if let clock = hostClock() { AXUIElementPerformAction(clock, kAXPressAction as CFString) }
        }
    }

    /// The Mac's own clock: from macOS 27 on MenuBarAgent has it, inside a group; Control Center before.
    static func hostClock() -> AXUIElement? {
        func value(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
            var v: CFTypeRef?
            AXUIElementSetMessagingTimeout(e, 0.4)
            return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
        }
        func children(_ e: AXUIElement) -> [AXUIElement] { value(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
        for id in ["com.apple.MenuBarAgent", "com.apple.controlcenter"] {
            guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.processIdentifier,
                  let bar = value(AXUIElementCreateApplication(pid), kAXExtrasMenuBarAttribute),
                  CFGetTypeID(bar) == AXUIElementGetTypeID() else { continue }
            let items = children(bar as! AXUIElement)
            if let clock = (items + items.flatMap(children)).first(where: { value($0, kAXIdentifierAttribute) as? String == "com.apple.menuextra.clock" }) { return clock }
        }
        return nil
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
        guard let element = help?.element else { return [.label("No Help Available")] }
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
        func label(_ p: Part) -> String {
            switch p {
            case .keyboard: return "Keyboard menu"
            case .help, .balloon: return "Help"
            case .app, .appNamed: return "Application menu, \(front?.localizedName ?? "")"
            case .displays: return "Displays"
            case .wifi: return "Wi-Fi — " + MenuHardwareStatus.current.wifiLabel
            case .notifications: return "Notification Center"
            case .volume: return "Volume"
            case .battery: return MenuHardwareStatus.current.batteryLabel
            case .clock: return clockText
            case .spotlight: return "Spotlight"
            case .seti: return "SETI@home"
            }
        }
        axParts = [AccessibleHotspot.make(in: self, label: luna || be ? "System menu" : "Apple menu", rect: appleRect, role: .menuBarItem) { [weak self] in self?.open(.apple) }]
            + zip(ownTitles.indices, ownTitleRects).map { i, r in
                AccessibleHotspot.make(in: self, label: ownTitles[i], rect: r, role: .menuBarItem) { [weak self] in self?.open(.title(i)) }
            }
            + shownMenus.map { m in
                AccessibleHotspot.make(in: self, label: m.title, rect: titleRect(m), role: .menuBarItem) { ClassicMenuBarController.shared.press(m) }
            }
            + partRects.map { part, r in
                AccessibleHotspot.make(in: self, label: label(part), rect: r, role: .menuBarItem) { [weak self] in self?.open(.part(part)) }
            }
            + [AccessibleHotspot.make(in: self, label: "Show macOS menu bar", rect: revealRect, role: .menuBarItem) {
                ClassicMenuBarController.shared.revealMac()
            }]
        return axParts
    }
}

private extension NSImage {
    /// The picture in one colour, its shape kept.
    func tinted(_ colour: NSColor) -> NSImage {
        NSImage(size: size, flipped: false) { r in
            self.draw(in: r); colour.set(); r.fill(using: .sourceAtop); return true
        }
    }
}

/// The Mac OS X volume menu, 10.1 to 10.9: a narrow menu holding nothing but a vertical slider.
/// Drawn, since an NSSlider in an NSMenu brings today's look into an Aqua bar.
final class AquaVolumeMenu {
    static let shared = AquaVolumeMenu()
    private init() {}

    private var panel: NSPanel?
    private var monitors: [Any] = []
    private var onClose: (() -> Void)?
    /// The timestamp of the click that closed the menu, so the bar does not reopen it on it.
    private(set) var closedBy: TimeInterval?

    func show(below anchor: NSRect, lion: Bool, onClose: @escaping () -> Void) {
        close()
        let size = NSSize(width: 28, height: 126)
        let p = NSPanel(contentRect: NSRect(x: (anchor.midX - size.width / 2).rounded(), y: anchor.minY - size.height,
                                            width: size.width, height: size.height),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .popUpMenu
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        let view = AquaVolumeView(frame: NSRect(origin: .zero, size: size))
        view.lion = lion
        p.contentView = view
        p.orderFrontRegardless()
        panel = p
        self.onClose = onClose
        closedBy = nil
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.close() },
            NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] e in
                guard let self else { return e }
                if e.type == .keyDown {
                    if e.keyCode == 53 || e.keyCode == 36 { self.close(); return nil }   // Escape, Return
                    return e
                }
                if e.window !== self.panel { self.closedBy = e.timestamp; self.close() }
                return e
            },
        ].compactMap { $0 }
    }

    func close() {
        monitors.forEach(NSEvent.removeMonitor); monitors = []
        panel?.orderOut(nil); panel = nil
        let done = onClose; onClose = nil
        done?()
    }
}

private final class AquaVolumeView: NSView {
    var lion = false
    private var level = CGFloat(SystemVolume.isMuted ? 0 : SystemVolume.level ?? 0.5)

    private var track: NSRect { NSRect(x: bounds.midX - 2.5, y: 14, width: 5, height: bounds.height - 28) }
    private var thumb: NSRect {
        NSRect(x: bounds.midX - 7.5, y: (track.minY + level * track.height - 7.5).rounded(), width: 15, height: 15)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let b = bounds
        let dark = AquaDark.current
        if let dark {
            dark.drawMenu(b)
        } else if lion {
            // Mountain Lion's menus: near-white, a little see-through, rounded.
            NSColor(white: 0.97, alpha: 0.96).setFill()
            NSBezierPath(roundedRect: b, xRadius: 5, yRadius: 5).fill()
        } else {
            // Tiger's: the faint pinstripes of the Aqua menu.
            let ground: [CGFloat] = [0xF4, 0xEF, 0xE4, 0xEF].map { $0 / 255 }
            for y in 0..<Int(b.height) {
                let v = ground[y % 4]
                NSColor(srgbRed: v, green: v + 0.008, blue: min(1, v + 0.02), alpha: 0.96).setFill()
                NSRect(x: 0, y: CGFloat(y), width: b.width, height: 1).fill()
            }
        }
        // The groove, darker along its edge.
        let groove = NSBezierPath(roundedRect: track, xRadius: 2.5, yRadius: 2.5)
        (dark?.color(\.field) ?? NSColor(white: 0.78, alpha: 1)).setFill(); groove.fill()
        (dark?.color(\.edge) ?? NSColor(white: 0.55, alpha: 1)).setStroke(); groove.lineWidth = 1; groove.stroke()
        // The knob: a round glass bead, light above, darker below.
        let knob = NSBezierPath(ovalIn: thumb.insetBy(dx: 0.5, dy: 0.5))
        NSGradient(colors: [NSColor(white: 0.74, alpha: 1), NSColor(white: 0.99, alpha: 1)])?.draw(in: knob, angle: 90)
        NSColor(white: 0.45, alpha: 1).setStroke(); knob.lineWidth = 1; knob.stroke()
        NSColor(white: 1, alpha: 0.9).setFill()
        NSBezierPath(ovalIn: NSRect(x: thumb.midX - 3.5, y: thumb.maxY - 6, width: 7, height: 4)).fill()
    }

    override func mouseDown(with event: NSEvent) { set(at: convert(event.locationInWindow, from: nil)) }
    override func mouseDragged(with event: NSEvent) { set(at: convert(event.locationInWindow, from: nil)) }
    override func mouseUp(with event: NSEvent) { NSSound(named: "Pop")?.play() }   // 10.x played a sample at the new level
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 126: step(0.0625)
        case 125: step(-0.0625)
        default: super.keyDown(with: event)
        }
    }

    private func set(at p: NSPoint) {
        level = min(max((p.y - track.minY) / track.height, 0), 1)
        apply()
    }
    private func step(_ d: CGFloat) { level = min(max(level + d, 0), 1); apply() }
    private func apply() {
        SystemVolume.level = Float(level)
        if SystemVolume.isMuted && level > 0 { SystemVolume.isMuted = false }
        needsDisplay = true
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .slider }
    override func accessibilityLabel() -> String? { "Volume" }
    override func accessibilityValue() -> Any? { NSNumber(value: Double(level)) }
    override func accessibilityPerformIncrement() -> Bool { step(0.0625); return true }
    override func accessibilityPerformDecrement() -> Bool { step(-0.0625); return true }
}

/// The wallpaper's colour just under the menu bar, 48 samples across the screen (after CopyCat):
/// what the translucent bars of 10.5 to 10.9 take their hue from. Read from the picture RetroMac
/// set, so no capture is needed; under the bar, as the copy set may have a strip painted in.
enum MenuBarWallpaperTint {
    private static var cache: (key: String, image: CGImage?)?

    static func strip(for screen: NSScreen) -> CGImage? {
        guard let url = ThemeManager.shared.shownWallpaper(on: screen) else { return nil }
        let key = "\(url.path) \(screen.frame.size)"
        if let cache, cache.key == key { return cache.image }
        let image = strip(of: url, screen: screen.frame.size, bar: 22)
        cache = (key, image)
        return image
    }

    /// The band `bar` points tall below the top `bar` points of `url` laid on a `screen`-sized
    /// desktop the way macOS fills it (scaled to cover, centred), averaged into 48 × 1 pixels.
    static func strip(of url: URL, screen: CGSize, bar: CGFloat) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 960] as CFDictionary),
              screen.width > 0, screen.height > 0 else { return nil }
        let iw = CGFloat(image.width), ih = CGFloat(image.height)
        let s = max(screen.width / iw, screen.height / ih)   // points per image pixel
        let band = CGRect(x: (iw * s - screen.width) / 2 / s, y: ((ih * s - screen.height) / 2 + bar) / s,
                          width: screen.width / s, height: max(1, bar / s)).integral
        guard let cropped = image.cropping(to: band) else { return nil }
        let columns = 48, across = 10, rows = 4, width = columns * across
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: width, height: rows, bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = ctx.data else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: width, height: rows))
        let px = data.bindMemory(to: UInt8.self, capacity: width * rows * 4)
        var out = [UInt8](repeating: 255, count: columns * 4)
        for c in 0..<columns {
            for ch in 0..<3 {
                var sum = 0
                for y in 0..<rows { for x in c * across..<(c + 1) * across { sum += Int(px[(y * width + x) * 4 + ch]) } }
                out[c * 4 + ch] = UInt8(sum / (rows * across))
            }
        }
        guard let provider = CGDataProvider(data: Data(out) as CFData) else { return nil }
        return CGImage(width: columns, height: 1, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: columns * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
