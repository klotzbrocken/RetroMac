import AppKit
import SystemConfiguration

/// Mac OS 9's Apple menu, opened from the Apple cover in the menu bar (`RainbowAppleController`
/// hands the click over when the theme declares `menuBar.appleMenu`). The items are the ones a
/// fresh Mac OS 9 had, each pointed at what macOS has today; Recent Applications, Recent
/// Documents and Favorites come from the same lists the Finder keeps.
final class AppleMenuController {

    static let shared = AppleMenuController()
    private init() {}

    func popUp(below rect: NSRect, in window: NSWindow) {
        if PlatinumMenuController.shared.isOpen { PlatinumMenuController.shared.dismissAll(); return }
        PlatinumMenuController.shared.ignoreClickWindow = window
        PlatinumMenuController.shared.show(items(), below: rect, look: Self.look)
    }

    private static var look: RetroMenuLook {
        if MacLuna.isOn { return .luna }
        if MacBeOS.isOn { return .be }
        let cfg = ThemeManager.shared.activeTheme?.config
        if cfg?.hasMountainLionAppleMenu == true || cfg?.hasSnowLeopardAppleMenu == true || cfg?.hasTigerAppleMenu == true { return .lion }
        return cfg?.hasMacOSXAppleMenu == true ? .aqua : .platinum
    }

    /// The launcher shortcut on a theme with its own Apple menu: the menu, below the Apple in the
    /// menu bar (or where it would be, when the cover is not up).
    func popUpFromKeyboard() -> Bool {
        guard ThemeManager.shared.activeTheme?.config.hasAppleMenu == true, let screen = NSScreen.main else { return false }
        if let cover = RainbowAppleController.shared.coverWindow {
            popUp(below: cover.frame, in: cover)
        } else {
            let bar = screen.frame.maxY - screen.visibleFrame.maxY
            PlatinumMenuController.shared.show(items(), below: NSRect(x: screen.frame.minX + 8, y: screen.frame.maxY - bar, width: 30, height: bar),
                                               look: Self.look)
        }
        return true
    }

    /// The menu of the day, first level in the theme's own pictures (icons/…).
    func items() -> [PlatinumMenuItem] {
        if ThemeManager.shared.activeTheme?.config.hasSystem7AppleMenu == true { return system7Items() }
        if MacLuna.isOn { return lunaItems() }
        if ThemeManager.shared.activeTheme?.config.hasMacOSXAppleMenu == true { return macOSXItems() }
        if ThemeManager.shared.activeTheme?.config.hasMountainLionAppleMenu == true { return mountainLionItems() }
        if ThemeManager.shared.activeTheme?.config.hasSnowLeopardAppleMenu == true { return snowLeopardItems() }
        if ThemeManager.shared.activeTheme?.config.hasTigerAppleMenu == true { return tigerItems() }
        if PlatinumBar.isCopland { return coplandItems() }
        return [.action("About This Computer…", icon: themeIcon("computer.png")) { ClassicAbout.show(.macOS9) },
         .separator(),
         submenu("Applications", icon: themeIcon("folder.png")) { Self.entries(Self.applications()) },
         app("Apple System Profiler", "/System/Applications/Utilities/System Information.app", icon: "profiler.png"),
         app("Calculator", "/System/Applications/Calculator.app", icon: "calculator.png"),
         open("Chooser", "x-apple.systempreferences:com.apple.Print-Scan-Settings.extension", icon: "chooser.png"),
         submenu("Control Panels", icon: themeIcon("settings.png")) { Self.entries(Self.controlPanels()) },
         submenu("Favorites", icon: themeIcon("favorites.png")) { Self.entries(Self.sharedList("FavoriteItems")) },
         file("Network Browser", "/Network", icon: "network.png"),
         submenu("Recent Applications", icon: themeIcon("recent-apps.png")) { Self.entries(Self.sharedList("RecentApplications")) },
         submenu("Recent Documents", icon: themeIcon("recent-docs.png")) { Self.entries(Self.sharedList("RecentDocuments")) },
         submenu("Recent Servers", icon: themeIcon("recent-servers.png")) { Self.entries(Self.sharedList("RecentServers")) },
         app("Sherlock 2", "/System/Library/CoreServices/Spotlight.app", icon: "sherlock.png"),
         app("Stickies", "/System/Applications/Stickies.app", icon: "stickies.png")]
    }

    /// Copland's Apple menu: what a developer release of 1996 can have had, so no Sherlock and
    /// nothing else Mac OS 8.5 or 9 brought. Which rows D11E4 itself listed, and in what order, is
    /// not known; this order is RetroMac's.
    func coplandItems() -> [PlatinumMenuItem] {
        [.action("About This Computer\u{2026}", icon: themeIcon("computer.png")) { ClassicAbout.show(.copland) },
         .separator(),
         submenu("Applications", icon: themeIcon("folder.png")) { Self.entries(Self.applications()) },
         app("Calculator", "/System/Applications/Calculator.app", icon: "menu-calculator.png"),
         submenu("Control Panels", icon: themeIcon("menu-settings.png")) {
             Self.controlPanels().map { e in
                 e.title == "Desktop Pictures" ? .action("Desktop Patterns") { CoplandPatterns.show() } : .action(e.title) { Self.openTarget(e.path) }
             }
         },
         .separator(),
         submenu("Recent Applications", icon: themeIcon("menu-recent-apps.png")) { Self.recent("RecentApplications") },
         submenu("Recent Documents", icon: themeIcon("menu-recent-docs.png")) { Self.recent("RecentDocuments") }]
    }
    private static func recent(_ list: String) -> [PlatinumMenuItem] {
        let e = entries(sharedList(list))
        return e.isEmpty ? [.label("None")] : e
    }

    /// Rhapsody DR2's Apple menu, row for row after Maik's DR2 screenshot: About Workspace Manager,
    /// the programs, the recent lists and the developer tools, each opening the program that does
    /// the job today. Xcode stands in for Interface Builder and Project Builder; JavaBrowser has no
    /// successor and stays dimmed. No icons, as in DR2.
    func rhapsodyItems() -> [PlatinumMenuItem] {
        func run(_ title: String, _ path: String) -> PlatinumMenuItem {
            .action(title, dimmed: !FileManager.default.fileExists(atPath: path)) { Self.openTarget(path) }
        }
        func recent(_ title: String, _ list: String) -> PlatinumMenuItem {
            .submenu(title, rows: { let e = Self.entries(Self.sharedList(list)); return e.isEmpty ? [.label("None")] : e })
        }
        let xcode = "/Applications/Xcode.app"
        return [
            .action("About Workspace Manager") { RhapsodyAboutWindow.show() },
            .separator(),
            run("Clock", "/System/Applications/Clock.app"),
            run("Grab", "/System/Applications/Utilities/Screenshot.app"),
            run("MailViewer", "/System/Applications/Mail.app"),
            run("Preferences", "/System/Applications/System Settings.app"),
            run("Preview", "/System/Applications/Preview.app"),
            .action("PrintManager") { Self.openTarget("x-apple.systempreferences:com.apple.Print-Scan-Settings.extension") },
            run("Stickies", "/System/Applications/Stickies.app"),
            run("Terminal", "/System/Applications/Utilities/Terminal.app"),
            run("TextEdit", "/System/Applications/TextEdit.app"),
            .separator(),
            recent("Recent Applications", "RecentApplications"),
            recent("Recent Documents", "RecentDocuments"),
            .separator(),
            run("FileMerge", xcode + "/Contents/Applications/FileMerge.app"),
            run("InterfaceBuilder", xcode),
            .action("JavaBrowser", dimmed: true) {},
            run("ProjectBuilder", xcode),
        ]
    }

    /// System 6's Apple menu: About the Finder, then the desk accessories a fresh System 6.0.8 had,
    /// each in the modern app that does the job. No Control Panels folder or Applications, which
    /// came with System 7.
    func system6Items() -> [PlatinumMenuItem] {
        [open("About the Finder\u{2026}", "x-apple.systempreferences:com.apple.SystemProfiler.AboutExtension"),
         .separator(),
         app("Alarm Clock", "/System/Applications/Clock.app"),
         app("Calculator", "/System/Applications/Calculator.app"),
         open("Chooser", "x-apple.systempreferences:com.apple.Print-Scan-Settings.extension"),
         app("Control Panel", "/System/Applications/System Settings.app"),
         app("Find File", "/System/Library/CoreServices/Spotlight.app"),
         open("Key Caps", "x-apple.systempreferences:com.apple.Keyboard-Settings.extension"),
         app("Note Pad", "/System/Applications/Notes.app"),
         app("Scrapbook", "/System/Applications/Photos.app")]
    }

    /// System 7.1's Apple menu: About This Macintosh, then the desk accessories and Control
    /// Panels, in the modern app that does each job, and — as every System 7 user put an alias
    /// of it into Apple Menu Items — the Applications folder, to start programs from. Sorted
    /// by name, as the menu always was. No Favorites, recent lists, Network Browser or
    /// Sherlock, which came later.
    func system7Items() -> [PlatinumMenuItem] {
        [open("About This Macintosh\u{2026}", "x-apple.systempreferences:com.apple.SystemProfiler.AboutExtension", icon: "computer.png"),
         .separator(),
         app("Alarm Clock", "/System/Applications/Clock.app"),
         submenu("Applications", icon: themeIcon("folder.png")) { Self.entries(Self.applications()) },
         app("Calculator", "/System/Applications/Calculator.app", icon: "calculator.png"),
         open("Chooser", "x-apple.systempreferences:com.apple.Print-Scan-Settings.extension", icon: "chooser.png"),
         submenu("Control Panels", icon: themeIcon("settings.png")) { Self.entries(Self.controlPanels()) },
         open("Key Caps", "x-apple.systempreferences:com.apple.Keyboard-Settings.extension"),
         app("Note Pad", "/System/Applications/Notes.app", icon: "notes.png"),
         app("Scrapbook", "/System/Applications/Photos.app", icon: "photos.png")]
    }

    /// Mac OS X 10.0's Apple menu, row for row, each pointed at what does the job today. The
    /// Dock submenu drives RetroMac's dock (magnification, hiding); Restart, Shut Down and
    /// Log Out ask first, through the system's own dialogs, as they did.
    func macOSXItems() -> [PlatinumMenuItem] {
        let theme = ThemeManager.shared.activeTheme?.config
        let name = theme?.settingsKey ?? ""
        let magnifying = AppSettings.shared.dockMagnification
        let hiding = AppSettings.shared.themeDockAutoHide[name] ?? false
        return [
            .action("About This Mac") { ClassicAbout.show(.macOSX) },
            .action("Get Mac OS X Software\u{2026}") { Self.openTarget("/System/Applications/App Store.app") },
            .separator(),
            .action("System Preferences\u{2026}") { Self.openTarget("/System/Applications/System Settings.app") },
            .submenu("Dock", [
                .action(magnifying ? "Turn Magnification Off" : "Turn Magnification On") { AppSettings.shared.dockMagnification.toggle() },
                .action(hiding ? "Turn Hiding Off" : "Turn Hiding On", shortcut: "\u{2325}\u{2318}D") {
                    AppSettings.shared.themeDockAutoHide[name] = !hiding
                },
                .separator(),
                .action("Dock Preferences\u{2026}") { NSApp.sendAction(Selector(("openSettings")), to: nil, from: nil) },
            ]),
            .submenu("Location", rows: { Self.locationRows() }),
            .separator(),
            .submenu("Recent Items", rows: {
                let apps = Self.entries(Self.sharedList("RecentApplications"))
                let docs = Self.entries(Self.sharedList("RecentDocuments"))
                return [.label("Applications")] + (apps.isEmpty ? [.label("None")] : apps)
                    + [.separator(), .label("Documents")] + (docs.isEmpty ? [.label("None")] : docs)
            }),
            .separator(),
            .action("Force Quit\u{2026}") { Self.forceQuitWindow() },
            .separator(),
            .action("Sleep") {
                let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset"); p.arguments = ["sleepnow"]
                try? p.run()
            },
            .action("Restart") { Self.askLoginWindow("rrst") },
            .action("Shut Down") { Self.askLoginWindow("rsdn") },
            .separator(),
            .action("Log Out\u{2026}", shortcut: "\u{21E7}\u{2318}Q") { Self.askLoginWindow("rlgo") },
        ]
    }

    /// Mac OS X · Luna's system menu: 10.0's rows without the software shop, with the later keys and names.
    func lunaItems() -> [PlatinumMenuItem] {
        macOSXItems().filter { $0.title != "Get Mac OS X Software\u{2026}" }.map { row in
            row.title == "Force Quit\u{2026}" ? .action(row.title, shortcut: "\u{2325}\u{2318}\u{238B}") { Self.forceQuitWindow() } : lateRow(row)
        }
    }

    /// OS X 10.8's Apple menu, row for row: its own About This Mac, Software Update and the App
    /// Store, the Dock submenu, Recent Items, Force Quit, Sleep/Restart/Shut Down and Log Out with
    /// the user's full name.
    func mountainLionItems() -> [PlatinumMenuItem] {
        var rows = macOSXItems()
        rows.removeAll { $0.title == "Get Mac OS X Software\u{2026}" || $0.title == "Location" }
        if let i = rows.firstIndex(where: { $0.title == "About This Mac" }) {
            let variant: MountainLionAboutWindow.Variant = ThemeManager.shared.activeTheme?.config.id == "com.retromac.apple.mavericks" ? .mavericks : .mountainLion
            rows[i] = .action("About This Mac") { MountainLionAboutWindow.shared.show(variant) }
            rows.insert(softwareUpdate, at: i + 1)
            rows.insert(.action("App Store\u{2026}") { Self.openTarget("/System/Applications/App Store.app") }, at: i + 2)
        }
        for (i, row) in rows.enumerated() {
            switch row.title {
            case "Force Quit\u{2026}": rows[i] = .action("Force Quit\u{2026}", shortcut: "\u{2325}\u{2318}\u{238B}") { Self.forceQuitWindow() }
            default: rows[i] = lateRow(row)
            }
        }
        // 10.8 had no rule between About and the update rows: the first separator follows App Store.
        return rows
    }

    /// Mac OS X 10.4's Apple menu, row for row: 10.6's with Tiger's own About This Mac, Mac OS X
    /// Software where 10.6.6 put the App Store, and Sleep without a shortcut.
    func tigerItems() -> [PlatinumMenuItem] {
        snowLeopardItems().map { row in
            switch row.title {
            case "About This Mac": return .action("About This Mac") { TigerAboutWindow.shared.show() }
            case "App Store\u{2026}": return .action("Mac OS X Software\u{2026}") { Self.openTarget("/System/Applications/App Store.app") }
            case "Sleep": return .action("Sleep") {
                let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset"); p.arguments = ["sleepnow"]
                try? p.run()
            }
            default: return row
            }
        }
    }

    /// Mac OS X 10.6.8's Apple menu, row for row (Lastenheft 39): About This Mac (its own window),
    /// Software Update and the App Store (10.6.6 on), Location, Force Quit… with ⌥⌘⎋ (it asks in
    /// the Force Quit window, kills nothing itself), and Log Out with the user's full name.
    func snowLeopardItems() -> [PlatinumMenuItem] {
        var rows = macOSXItems()
        if let i = rows.firstIndex(where: { $0.title == "Get Mac OS X Software\u{2026}" }) {
            rows[i] = .action("App Store\u{2026}") { Self.openTarget("/System/Applications/App Store.app") }
            rows.insert(softwareUpdate, at: i)
        }
        for (i, row) in rows.enumerated() {
            switch row.title {
            case "About This Mac":
                rows[i] = .action("About This Mac") { MountainLionAboutWindow.shared.show(.snowLeopard) }
            case "Force Quit\u{2026}":
                rows[i] = .action("Force Quit\u{2026}", shortcut: "\u{2325}\u{2318}\u{238B}") { Self.forceQuitWindow() }
            case "Sleep":
                rows[i] = .action("Sleep", shortcut: "\u{2325}\u{2318}\u{23CF}") {
                    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset"); p.arguments = ["sleepnow"]
                    try? p.run()
                }
            default: rows[i] = lateRow(row)
            }
        }
        return rows
    }

    private var softwareUpdate: PlatinumMenuItem {
        .action("Software Update\u{2026}") { Self.openTarget("x-apple.systempreferences:com.apple.Software-Update-Settings.extension") }
    }

    /// The rows the later systems wrote differently from 10.0: Restart and Shut Down with their
    /// dots, Log Out with the user's full name.
    private func lateRow(_ row: PlatinumMenuItem) -> PlatinumMenuItem {
        switch row.title {
        case "Restart": return .action("Restart\u{2026}") { Self.askLoginWindow("rrst") }
        case "Shut Down": return .action("Shut Down\u{2026}") { Self.askLoginWindow("rsdn") }
        case "Log Out\u{2026}": return .action("Log Out \(NSFullUserName())\u{2026}", shortcut: "\u{21E7}\u{2318}Q") { Self.askLoginWindow("rlgo") }
        default: return row
        }
    }

    /// Restart ("rrst"), Shut Down ("rsdn") or Log Out ("rlgo") the way the Apple menu does it:
    /// the request goes to loginwindow, which asks the user first.
    static func askLoginWindow(_ event: String) {
        NSAppleScript(source: "tell application \"loginwindow\" to \u{00AB}event aevt\(event)\u{00BB}")?.executeAndReturnError(nil)
    }

    /// The Force Quit Applications window: ⌥⌘⎋, sent as the keyboard would (needs the
    /// Accessibility permission RetroMac asks for its title bars). Without it RetroMac says so
    /// and offers the setting or Activity Monitor (Lastenheft 39).
    static func forceQuitWindow() {
        guard AXIsProcessTrusted(), let src = CGEventSource(stateID: .hidSystemState) else {
            let a = NSAlert()
            a.messageText = L("Force Quit needs Accessibility access")
            a.informativeText = L("RetroMac opens the Force Quit Applications window by pressing ⌥⌘⎋ for you, which macOS only allows with Accessibility access. Allow RetroMac under Privacy & Security › Accessibility, or quit the program in Activity Monitor.")
            a.addButton(withTitle: L("Open Accessibility Settings"))
            a.addButton(withTitle: L("Open Activity Monitor"))
            a.addButton(withTitle: L("Cancel"))
            NSApp.activate(ignoringOtherApps: true)
            switch a.runModal() {
            case .alertFirstButtonReturn: openTarget("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
            case .alertSecondButtonReturn: openTarget("/System/Applications/Utilities/Activity Monitor.app")
            default: break
            }
            return
        }
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: 53, keyDown: down)   // Escape
            e?.flags = [.maskCommand, .maskAlternate]
            e?.post(tap: .cghidEventTap)
        }
    }

    // MARK: Items

    private func open(_ title: String, _ url: String, icon: String? = nil) -> PlatinumMenuItem {
        .action(title, icon: icon.flatMap { Self.themeIcon($0) }) { Self.openTarget(url) }
    }
    private func app(_ title: String, _ path: String, icon: String? = nil) -> PlatinumMenuItem {
        .action(title, icon: icon.flatMap { Self.themeIcon($0) } ?? Self.smallIcon(forPath: path),
                dimmed: !FileManager.default.fileExists(atPath: path)) { Self.openTarget(path) }
    }
    private func file(_ title: String, _ path: String, icon: String? = nil) -> PlatinumMenuItem {
        .action(title, icon: icon.flatMap { Self.themeIcon($0) }) { Self.openTarget(path) }
    }
    /// A submenu row built on the way in (`PlatinumMenuItem.submenu(_:icon:rows:)`).
    private func submenu(_ title: String, icon: NSImage?, _ rows: @escaping () -> [PlatinumMenuItem]) -> PlatinumMenuItem {
        .submenu(title, icon: icon, rows: rows)
    }
    private func themeIcon(_ name: String) -> NSImage? { Self.themeIcon(name) }

    /// A list of places as menu rows, each with the small icon of its file.
    static func entries(_ entries: [(title: String, path: String)]) -> [PlatinumMenuItem] {
        entries.map { e in
            .action(e.title, icon: e.path.hasPrefix("x-apple") ? nil : smallIcon(forPath: e.path)) { openTarget(e.path) }
        }
    }

    /// A Settings pane URL, an application, or a file or folder.
    /// The Mac's own network locations, the one in use ticked, as 10.0 to 10.6 listed them.
    /// Picking another switches through scselect; refused, Network settings open instead.
    static func locationRows() -> [PlatinumMenuItem] {
        let network = "x-apple.systempreferences:com.apple.Network-Settings.extension"
        var rows: [PlatinumMenuItem] = []
        if let prefs = SCPreferencesCreate(nil, "RetroMac" as CFString, nil),
           let sets = SCNetworkSetCopyAll(prefs) as? [SCNetworkSet] {
            let current = SCNetworkSetCopyCurrent(prefs).flatMap { SCNetworkSetGetSetID($0) as String? }
            let named = sets.compactMap { set -> (String, String)? in
                guard let id = SCNetworkSetGetSetID(set) as String? else { return nil }
                return (SCNetworkSetGetName(set) as String? ?? id, id)
            }.sorted { $0.0.localizedStandardCompare($1.0) == .orderedAscending }
            for (name, id) in named {
                rows.append(.action(name, ticked: id == current) {
                    guard id != current else { return }
                    DispatchQueue.global().async {
                        let p = Process()
                        p.executableURL = URL(fileURLWithPath: "/usr/sbin/scselect")
                        p.arguments = [id]
                        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
                        let ok = (try? p.run()) != nil && { p.waitUntilExit(); return p.terminationStatus == 0 }()
                        if !ok { DispatchQueue.main.async { openTarget(network) } }
                    }
                })
            }
        }
        if !rows.isEmpty { rows.append(.separator()) }
        rows.append(.action("Network Preferences\u{2026}") { openTarget(network) })
        return rows
    }

    static func openTarget(_ target: String) {
        if target.hasPrefix("x-apple"), let u = URL(string: target) { NSWorkspace.shared.open(u); return }
        let url = URL(fileURLWithPath: target)
        if target.hasSuffix(".app") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        } else if PlatinumBar.isCopland, FileOperations.isPlainFolder(url) {
            AppFolderController.showFolder(url)
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    /// The pictures the theme does not have yet, and what stands in for them meanwhile.
    static let standIns: [String: String] = [
        "profiler.png": "memory.png", "chooser.png": "printer.png", "favorites.png": "folder.png",
        "recent-apps.png": "folder.png", "recent-docs.png": "folder.png", "recent-servers.png": "network.png",
        "calculator.png": "generic.png", "stickies.png": "notes.png",
    ]

    /// A 16 pt picture from the theme's icons folder, for the first-level items; a picture
    /// the theme lacks falls back to its stand-in, then to the theme's generic icon.
    static func themeIcon(_ name: String) -> NSImage? {
        guard let theme = ThemeManager.shared.activeTheme else { return nil }
        let key = "\(theme.stableID)|theme|\(name)" as NSString
        if let hit = iconCache.object(forKey: key) { return hit }
        for candidate in [name, standIns[name], theme.config.fallbackIcon].compactMap({ $0 }) {
            guard let u = theme.iconResource(candidate), let i = NSImage(contentsOf: u) else { continue }
            let out = prepared(i, theme: theme)
            // "menu-<name>": the picture drawn anew at 16 px, for a 1x screen.
            if let small = theme.iconResource("menu-" + candidate).flatMap(NSImageRep.init(contentsOf:)) {
                out.representations.forEach { $0.size = out.size }
                small.size = out.size
                out.addRepresentation(small)
            }
            iconCache.setObject(out, forKey: key)
            return out
        }
        return nil
    }

    /// One 16 pt picture, in the theme's own palette: a 256-colour theme snaps it once, here,
    /// rather than every time a menu is drawn.
    private static func prepared(_ image: NSImage, theme: ThemeBundle) -> NSImage {
        if theme.config.hasMac256Palette { return Mac256.icon(image, points: 16, scale: 2) }
        let out = (image.copy() as? NSImage) ?? image
        out.size = NSSize(width: 16, height: 16)
        return out
    }

    /// Menu pictures, kept between openings: building them is a file read and, in a 256-colour
    /// theme, a pass over the picture.
    /// Emptied when the themes are read again: a theme installed anew keeps its id, and its old
    /// pictures would otherwise stay until RetroMac quit.
    static func clearIconCache() { iconCache.removeAllObjects() }
    private static let iconCache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>(); c.countLimit = 400; return c
    }()

    private func open(_ title: String, _ url: String, icon: String? = nil) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: #selector(openURL(_:)), keyEquivalent: "")
        i.target = self; i.representedObject = url
        i.image = icon.flatMap { Self.themeIcon($0) }
        return i
    }
    private func app(_ title: String, _ path: String, icon: String? = nil) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: #selector(openPath(_:)), keyEquivalent: "")
        i.target = self; i.representedObject = path
        i.image = icon.flatMap { Self.themeIcon($0) } ?? Self.smallIcon(forPath: path)
        i.isEnabled = FileManager.default.fileExists(atPath: path)
        return i
    }
    private func file(_ title: String, _ path: String, icon: String? = nil) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: #selector(openPath(_:)), keyEquivalent: "")
        i.target = self; i.representedObject = path
        i.image = icon.flatMap { Self.themeIcon($0) }
        return i
    }
    private func submenu(_ title: String, _ entries: [(title: String, path: String)], icon: String? = nil) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.image = icon.flatMap { Self.themeIcon($0) }
        let m = NSMenu(title: title)
        if entries.isEmpty {
            let none = m.addItem(withTitle: "None", action: nil, keyEquivalent: "")
            none.isEnabled = false
        }
        for e in entries {
            let item = m.addItem(withTitle: e.title, action: #selector(openPath(_:)), keyEquivalent: "")
            item.target = self; item.representedObject = e.path
            if !e.path.hasPrefix("x-apple") { item.image = Self.smallIcon(forPath: e.path) }
        }
        i.submenu = m
        return i
    }

    @objc private func openURL(_ sender: NSMenuItem) {
        if let s = sender.representedObject as? String, let u = URL(string: s) { NSWorkspace.shared.open(u) }
    }
    @objc private func openPath(_ sender: NSMenuItem) {
        guard let p = sender.representedObject as? String else { return }
        if p.hasPrefix("x-apple"), let u = URL(string: p) { NSWorkspace.shared.open(u); return }
        let url = URL(fileURLWithPath: p)
        if p.hasSuffix(".app") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    /// 16 pt icon: the theme's own for an app it knows (the Finder, TextEdit…), else the file's.
    static func smallIcon(forPath path: String) -> NSImage? {
        let themeID = ThemeManager.shared.activeTheme?.stableID ?? "-"
        let key = "\(themeID)|path|\(path)" as NSString
        if let hit = iconCache.object(forKey: key) { return hit }
        var img: NSImage?
        if path.hasSuffix(".app") {
            img = ThemeManager.shared.classicAppIcon(for: Bundle(path: path)?.bundleIdentifier)
        } else if let theme = ThemeManager.shared.activeTheme {
            // Folders and documents in the theme's own drawing, as the Finder of the day.
            var isDir: ObjCBool = false
            FileManager.default.fileExists(atPath: path, isDirectory: &isDir)
            img = theme.iconResource(isDir.boolValue ? "folder.png" : "document.png").flatMap { NSImage(contentsOf: $0) }
        }
        if img == nil { img = NSWorkspace.shared.icon(forFile: path) }
        guard let img else { return nil }
        let out = ThemeManager.shared.activeTheme.map { prepared(img, theme: $0) } ?? img
        iconCache.setObject(out, forKey: key)
        return out
    }

    // MARK: Sources

    /// The applications folder, top level, sorted by name.
    static func applications() -> [(title: String, path: String)] {
        let fm = FileManager.default
        var out: [(String, String)] = []
        for dir in ["/Applications", "/System/Applications"] {
            for name in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] where name.hasSuffix(".app") {
                out.append((String(name.dropLast(4)), dir + "/" + name))
            }
        }
        return out.sorted { $0.0.localizedCaseInsensitiveCompare($1.0) == .orderedAscending }
    }

    /// The control panels of the day, pointed at their Settings panes.
    static func controlPanels() -> [(title: String, path: String)] {
        [("Appearance", "x-apple.systempreferences:com.apple.Appearance-Settings.extension"),
         ("Date & Time", "x-apple.systempreferences:com.apple.Date-Time-Settings.extension"),
         ("Desktop Pictures", "x-apple.systempreferences:com.apple.Wallpaper-Settings.extension"),
         ("Energy Saver", "x-apple.systempreferences:com.apple.Battery-Settings.extension"),
         ("General Controls", "x-apple.systempreferences:com.apple.Desktop-Settings.extension"),
         ("Keyboard", "x-apple.systempreferences:com.apple.Keyboard-Settings.extension"),
         ("Monitors", "x-apple.systempreferences:com.apple.Displays-Settings.extension"),
         ("Mouse", "x-apple.systempreferences:com.apple.Mouse-Settings.extension"),
         ("Sound", "x-apple.systempreferences:com.apple.Sound-Settings.extension"),
         ("Startup Disk", "x-apple.systempreferences:com.apple.Startup-Disk-Settings.extension"),
         ("TCP/IP", "x-apple.systempreferences:com.apple.Network-Settings.extension"),
         ("Users & Groups", "x-apple.systempreferences:com.apple.Users-Groups-Settings.extension")]
    }

    /// One of the Finder's shared file lists (`~/Library/Application Support/com.apple.sharedfilelist/`),
    /// resolved to paths; items whose bookmark no longer resolves are left out.
    static func sharedList(_ name: String) -> [(title: String, path: String)] {
        sharedList(base: NSHomeDirectory() + "/Library/Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.\(name)")
    }

    /// The list at `base` plus the newest of .sfl4, .sfl3 and .sfl2 that exists.
    static func sharedList(base: String) -> [(title: String, path: String)] {
        guard let url = ["sfl4", "sfl3", "sfl2"].map({ URL(fileURLWithPath: base + "." + $0) }).first(where: { FileManager.default.fileExists(atPath: $0.path) }),
              let data = try? Data(contentsOf: url),
              let un = try? NSKeyedUnarchiver(forReadingFrom: data) else { return [] }
        un.requiresSecureCoding = false
        guard let root = un.decodeObject(forKey: "root") as? [String: Any],
              let items = root["items"] as? [[String: Any]] else { return [] }
        var out: [(String, String)] = []
        for it in items {
            guard let bm = it["Bookmark"] as? Data else { continue }
            var stale = false
            guard let u = try? URL(resolvingBookmarkData: bm, options: [.withoutUI, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &stale) else { continue }
            var title = u.lastPathComponent
            if title.hasSuffix(".app") { title = String(title.dropLast(4)) }
            out.append((title, u.path))
        }
        return out
    }
}
