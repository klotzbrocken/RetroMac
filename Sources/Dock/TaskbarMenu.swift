import AppKit

/// The right-click menu on the free taskbar, as each Windows had it (Lastenheft 64a, W07 B95 to
/// B7), and on the clock with Adjust Date/Time in front (C1, C2, C4). Only rows that work: no
/// Lock the Taskbar while the bar cannot be dragged, and Task Manager only where RetroMac has XP's.
/// RetroMac's own rows follow in a submenu of their own, never between Windows' commands.
#if DEBUG
extension NSMenu { static weak var qaOpen: NSMenu? }
#endif

enum TaskbarMenu {
    enum Command: Equatable { case toolbars, cascade, tileH, tileV, minimizeAll, showDesktop, undo, taskManager, properties, adjustTime }

    /// The rows in order, nil a separator, for a profile from `TrayArt.profile`.
    static func rows(_ profile: String, clock: Bool, taskManager: Bool) -> [Command?] {
        let modern = !["Win95", "NT4"].contains(profile)
        var r: [Command?] = clock ? [.adjustTime, nil] : []
        if modern { r += [.toolbars, nil] }
        r += [.cascade, .tileH, .tileV, ["XP", "LH4051", "Vista", "Win7"].contains(profile) ? .showDesktop : .minimizeAll, nil, .undo, nil]
        if taskManager { r += [.taskManager, nil] }
        return r + [.properties]
    }

    /// The row's words in that Windows (W07 table).
    static func title(_ c: Command, _ profile: String, undoing: String? = nil, desktopShown: Bool = false) -> String {
        let old = profile == "Win95" || profile == "NT4", vista = profile == "Vista", seven = profile == "Win7"
        switch c {
        case .toolbars: return "Toolbars"
        case .cascade: return old ? "Cascade" : seven ? "Cascade windows" : "Cascade Windows"
        case .tileH: return old ? "Tile Horizontally" : vista ? "Show Windows Stacked" : seven ? "Show windows stacked" : "Tile Windows Horizontally"
        case .tileV: return old ? "Tile Vertically" : vista ? "Show Windows Side by Side" : seven ? "Show windows side by side" : "Tile Windows Vertically"
        case .minimizeAll: return "Minimize All Windows"
        case .showDesktop: return desktopShown ? (seven ? "Show open windows" : "Show Open Windows") : (seven ? "Show the desktop" : "Show the Desktop")
        case .undo: return "Undo " + (undoing ?? "")
        case .taskManager: return seven ? "Start Task Manager" : "Task Manager"
        case .properties: return "Properties"
        case .adjustTime: return seven ? "Adjust date/time" : "Adjust Date/Time"
        }
    }

    static func make(profile: String, clock: Bool, retroMac: NSMenu) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let windows = arrangeable()
        let canArrange = AXIsProcessTrusted() && windows.count >= 2
        let theme = ThemeManager.shared.activeTheme?.config
        let hasToolbars = theme.map { !$0.isSuperbar && $0.dock.showQuickLaunch != false } ?? false
        var pendingSeparator = false
        for row in rows(profile, clock: clock, taskManager: TaskManagerController.wanted) {
            guard let row else { pendingSeparator = !menu.items.isEmpty; continue }
            if row == .undo && undo == nil { continue }   // Undo only after an arrangement
            if row == .toolbars && !hasToolbars { continue }   // 7's Superbar has no Quick Launch, and no other bar is there
            if pendingSeparator { menu.addItem(.separator()); pendingSeparator = false }
            let item = ClosureMenuItem(title: title(row, profile, undoing: undo?.label, desktopShown: DockView.desktopShown)) { run(row, profile) }
            switch row {
            case .cascade, .tileH, .tileV: item.isEnabled = canArrange
            case .minimizeAll: item.isEnabled = AXIsProcessTrusted() && windows.contains { $0.canMinimize }
            case .toolbars: item.submenu = toolbars(profile)
            default: break
            }
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let own = NSMenuItem(title: L("RetroMac Taskbar"), action: nil, keyEquivalent: "")
        own.submenu = retroMac
        menu.addItem(own)
        return menu
    }

    /// Toolbars ▸ only the bars RetroMac has: Quick Launch, ticked while it shows (W05, W07).
    private static func toolbars(_ profile: String) -> NSMenu {
        let sub = NSMenu()
        guard let theme = ThemeManager.shared.activeTheme?.config else { return sub }
        let item = ClosureMenuItem(title: "Quick Launch") {
            AppSettings.shared.themeQuickLaunchHidden[theme.settingsKey] = theme.showQuickLaunch ? true : nil
        }
        item.state = theme.showQuickLaunch ? .on : .off
        sub.addItem(item)
        return sub
    }

    private static func run(_ c: Command, _ profile: String) {
        switch c {
        case .cascade: arrange(c, profile) { Win31TaskList.cascadeFrames(count: $0, in: $1) }
        case .tileH: arrange(c, profile) { stackFrames(count: $0, in: $1, sideBySide: false) }
        case .tileV: arrange(c, profile) { stackFrames(count: $0, in: $1, sideBySide: true) }
        case .minimizeAll: minimizeAll()
        case .showDesktop: DockView.toggleShowDesktop()
        case .undo: undoLast()
        case .taskManager: TaskManagerController.shared.show()
        case .properties: AppDelegate.shared?.showSettings(tab: .look)
        case .adjustTime:
            if let url = URL(string: "x-apple.systempreferences:com.apple.Date-Time-Settings.extension") { NSWorkspace.shared.open(url) }
        case .toolbars: break
        }
    }

    /// The same menu as rows of the classic menu: each row runs its item's action, submenus fly out.
    static func classicItems(_ menu: NSMenu) -> [StartMenuPanel.MenuItem] {
        menu.items.filter { !$0.isHidden }.map { mi in
            if mi.isSeparatorItem { return StartMenuPanel.MenuItem(separator: true) }
            let run: (() -> Void)? = mi.submenu != nil ? nil : { if let a = mi.action { NSApp.sendAction(a, to: mi.target, from: mi) } }
            var it = StartMenuPanel.MenuItem(title: mi.title, action: run, submenuItems: mi.submenu.map(classicItems))
            it.isChecked = mi.state == .on
            it.isEnabled = mi.isEnabled
            return it
        }
    }

    // MARK: - Arranging, with one undo (W07 Anordnung)

    struct Target { let window: AXUIElement; let frame: CGRect; let canMinimize: Bool }
    /// What the last arrangement changed, each window's frame and whether it was minimized.
    private(set) static var undo: (label: String, targets: [Target], minimized: Bool)?

    /// The program windows that are open, not minimized and have a frame to move.
    private static func arrangeable() -> [Target] {
        MinimizedWindowTracker.shared.allWindows.filter { !$0.isMinimized && !$0.isAppLevel }.compactMap { e in
            guard let f = WorkAreaKeeper.frame(of: e.window) else { return nil }
            var settable: DarwinBoolean = false
            AXUIElementIsAttributeSettable(e.window, kAXMinimizedAttribute as CFString, &settable)
            return Target(window: e.window, frame: f, canMinimize: settable.boolValue)
        }
    }

    private static func arrange(_ c: Command, _ profile: String, _ layout: (Int, NSRect) -> [NSRect]) {
        let targets = arrangeable()
        guard AXIsProcessTrusted(), targets.count >= 2, let screen = NSScreen.main else { NSSound.beep(); return }
        let frames = layout(targets.count, workArea(screen))
        let top = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY   // AX counts down from the primary's top
        for (t, f) in zip(targets.reversed(), frames.reversed()) {
            WorkAreaKeeper.set(t.window, origin: CGPoint(x: f.minX, y: top - f.maxY))
            WorkAreaKeeper.set(t.window, size: f.size)
            AXUIElementPerformAction(t.window, kAXRaiseAction as CFString)
        }
        let seven = profile == "Win7"
        let label = c == .cascade ? "Cascade" : ["Vista", "Win7"].contains(profile)
            ? (c == .tileH ? (seven ? "Show stacked" : "Show Stacked") : (seven ? "Show side by side" : "Show Side by Side")) : "Tile"
        undo = (label, targets, false)
        MinimizedWindowTracker.shared.refreshSoon()
    }

    private static func minimizeAll() {
        let targets = arrangeable().filter(\.canMinimize)
        guard !targets.isEmpty else { NSSound.beep(); return }
        for t in targets { AXUIElementSetAttributeValue(t.window, kAXMinimizedAttribute as CFString, kCFBooleanTrue) }
        undo = ("Minimize All", targets, true)
        MinimizedWindowTracker.shared.refreshSoon()
    }

    /// Puts back only what the last command moved; windows opened since stay, closed ones stay closed.
    private static func undoLast() {
        guard let u = undo else { return }
        undo = nil
        for t in u.targets.reversed() {
            if u.minimized { AXUIElementSetAttributeValue(t.window, kAXMinimizedAttribute as CFString, kCFBooleanFalse) }
            WorkAreaKeeper.set(t.window, origin: t.frame.origin)
            WorkAreaKeeper.set(t.window, size: t.frame.size)
        }
        MinimizedWindowTracker.shared.refreshSoon()
    }

    /// The screen's free area, without RetroMac's taskbar on whichever edge it stands.
    private static func workArea(_ screen: NSScreen) -> NSRect {
        var vf = WorkArea.visible(of: screen)
        guard let bar = DockController.shared.dockWindowFrame, bar.intersects(vf) else { return vf }
        if bar.midY < vf.midY && bar.width > bar.height { vf.size.height = vf.maxY - bar.maxY; vf.origin.y = bar.maxY }
        else if bar.midX < vf.midX && bar.height > bar.width { vf.size.width = vf.maxX - bar.maxX; vf.origin.x = bar.maxX }
        else if bar.height > bar.width { vf.size.width = bar.minX - vf.minX }
        return vf
    }

    /// Stacked: one above the other across the width; side by side: columns down the height.
    static func stackFrames(count n: Int, in vf: NSRect, sideBySide: Bool) -> [NSRect] {
        guard n > 0 else { return [] }
        let k = CGFloat(n)
        return (0..<n).map { i in
            let f = CGFloat(i)
            return (sideBySide
                ? NSRect(x: vf.minX + vf.width * f / k, y: vf.minY, width: vf.width / k, height: vf.height)
                : NSRect(x: vf.minX, y: vf.maxY - vf.height * (f + 1) / k, width: vf.width, height: vf.height / k)).integral
        }
    }
}
