import AppKit

/// The Stream Deck of Lastenheft 69 (sections 11 to 13) on the Mac's side: the one shared key layout
/// (six apps, four themes), the 23 deck designs, their symbols, the Mac's state as the deck shows it
/// and the deck's commands. Everything here runs on the main thread; TVCastServer calls in with
/// `DispatchQueue.main.async` and answers on its own queue.
enum StreamDeck {

    // MARK: Layout (section 12.1)

    struct Layout: Equatable {
        var apps: [String]     // six bundle ids, row by row
        var themes: [String]   // four stable theme ids
        var version: Int
    }

    static let defaultApps = ["com.apple.finder", "com.apple.Safari", "com.apple.mail", "com.microsoft.Word", "com.spotify.client", "com.apple.Terminal"]
    static let defaultThemes = ["com.retromac.microsoft.windows95", "com.retromac.microsoft.windows-nt4-workstation",
                                "com.retromac.microsoft.windowsxp", "com.retromac.apple.snow-leopard"]

    static var layout: Layout {
        get {
            let d = UserDefaults.standard
            let apps = d.stringArray(forKey: "deckApps").flatMap { $0.count == 6 ? $0 : nil } ?? defaultApps
            let themes = d.stringArray(forKey: "deckThemes").flatMap { $0.count == 4 ? $0 : nil } ?? defaultThemes
            return Layout(apps: apps, themes: themes, version: d.integer(forKey: "deckLayoutVersion") + 1)
        }
        set {
            let d = UserDefaults.standard
            d.set(newValue.apps, forKey: "deckApps")
            d.set(newValue.themes, forKey: "deckThemes")
            d.set(newValue.version - 1, forKey: "deckLayoutVersion")
        }
    }

    // MARK: Designs (section 13)

    /// The 23 designs: the theme's stable id, the CSS class of the page (the bundle's folder name)
    /// and the short name the deck shows. Any other theme shows the neutral deck.
    static let designs: [(id: String, key: String, name: String)] = [
        ("com.retromac.microsoft.windows30", "Windows30", "Windows 3.0"),
        ("com.retromac.microsoft.windows31", "Windows31", "Windows 3.1"),
        ("com.retromac.microsoft.windows95", "Windows95", "Windows 95"),
        ("com.retromac.microsoft.windows-nt4-workstation", "WindowsNT4-Workstation", "Windows NT 4.0"),
        ("com.retromac.microsoft.windows98", "Windows98", "Windows 98"),
        ("com.retromac.microsoft.gaming-pc-1999", "GamingPC1999", "Gaming PC 99"),
        ("com.retromac.microsoft.windows2000", "Windows2000", "Windows 2000"),
        ("com.retromac.microsoft.windowsme", "WindowsMe", "Windows Me"),
        ("com.retromac.microsoft.windowsxp", "WindowsXP", "Windows XP"),
        ("com.retromac.microsoft.longhorn4051", "WindowsLonghorn4051", "Longhorn 4051"),
        ("com.retromac.microsoft.windowsvista", "WindowsVista", "Windows Vista"),
        ("com.retromac.microsoft.windows7", "Windows7", "Windows 7"),
        ("com.retromac.apple.system6", "MacOS6-Classic", "System 6"),
        ("com.retromac.apple.system7-authentic", "MacOS7-Authentic", "System 7.1"),
        ("com.retromac.apple.copland", "MacOS8-Copland", "Copland"),
        ("com.retromac.apple.rhapsody-dr2", "RhapsodyDR2", "Rhapsody DR2"),
        ("com.retromac.apple.macos9-authentic", "MacOS9-Authentic", "Mac OS 9"),
        ("com.retromac.apple.macos9", "MacOS9-Classic", "9.2 Classic"),
        ("com.retromac.apple.aqua-cheetah", "MacOSX-Cheetah", "Cheetah"),
        ("com.retromac.apple.tiger", "MacOSX-Tiger", "Tiger"),
        ("com.retromac.apple.snow-leopard", "MacOSX-SnowLeopard", "Snow Leopard"),
        ("com.retromac.apple.mountain-lion", "MacOSX-Aqua", "Mountain Lion"),
        ("com.retromac.apple.mavericks", "MacOSX-Mavericks", "Mavericks"),
    ]

    /// The deck's own symbols: clock, shader (computer), Live Wallpaper (screensaver), Rescue
    /// (menu-sysguard) and Crash (defrag). A design takes its own `icons/<symbol>.png`; where it
    /// has none, these stand in (the prototype's choices, "Folder/file" under Resources/Themes).
    static let symbols = ["clock", "computer", "screensaver", "menu-sysguard", "defrag"]
    private static let stand: [String: [String: String]] = [
        "Windows30": ["computer": "Windows30/controlpanel.png", "screensaver": "Windows30/paintbrush.png", "menu-sysguard": "Windows30/setup.png"],
        "Windows31": ["computer": "Windows31/controlpanel.png", "screensaver": "Windows31/paintbrush.png", "menu-sysguard": "Windows31/setup.png"],
        "WindowsXP": ["clock": "WindowsXP/xp_clock.png", "computer": "WindowsXP/xp_mycomputer.png", "menu-sysguard": "WindowsXP/xp_controlpanel.png"],
        "WindowsLonghorn4051": ["clock": "WindowsLonghorn4051/calculator.png"],
        "WindowsVista": ["clock": "WindowsVista/vista_clock.png", "computer": "WindowsVista/vista_computer.png",
                         "screensaver": "WindowsVista/vista_screensaver.png", "menu-sysguard": "WindowsVista/vista_controlpanel.png"],
        "Windows7": ["clock": "Windows7/win7_clock.png", "computer": "Windows7/win7_computer.png", "menu-sysguard": "Windows7/xp_controlpanel.png"],
        "MacOS6-Classic": ["menu-sysguard": "MacOS6-Classic/diskutility.png"],
        "MacOS7-Authentic": ["clock": "MacOS9-Classic/clock.png", "screensaver": "MacOS7-Authentic/photos.png", "menu-sysguard": "MacOS7-Authentic/diskutility.png"],
        "MacOS8-Copland": ["clock": "MacOS9-Classic/clock.png", "screensaver": "MacOS7-Authentic/photos.png", "menu-sysguard": "MacOS7-Authentic/diskutility.png"],
        "RhapsodyDR2": ["computer": "RhapsodyDR2/preferences.png", "screensaver": "RhapsodyDR2/photos.png", "menu-sysguard": "RhapsodyDR2/diskutility.png"],
        "MacOS9-Authentic": ["clock": "MacOS9-Classic/clock.png", "screensaver": "MacOS9-Authentic/photos.png", "menu-sysguard": "MacOS9-Authentic/diskutility.png"],
        "MacOS9-Classic": ["menu-sysguard": "MacOS9-Classic/diskutility.png"],
        "MacOSX-Cheetah": ["computer": "MacOSX-Cheetah/systempreferences.png", "menu-sysguard": "MacOSX-Cheetah/diskutility.png"],
        "MacOSX-Tiger": ["computer": "MacOSX-Tiger/systempreferences.png", "menu-sysguard": "MacOSX-Tiger/diskutility.png"],
        "MacOSX-SnowLeopard": ["computer": "MacOSX-SnowLeopard/systempreferences.png", "menu-sysguard": "MacOSX-SnowLeopard/diskutility.png"],
        "MacOSX-Aqua": ["computer": "MacOSX-Aqua/systempreferences.png", "menu-sysguard": "MacOSX-Aqua/diskutility.png"],
        "MacOSX-Mavericks": ["computer": "MacOSX-Mavericks/systempreferences.png", "menu-sysguard": "MacOSX-Mavericks/diskutility.png"],
    ]

    static var themesFolder: URL { Bundle.main.resourceURL!.appendingPathComponent("Themes") }

    /// The file for one of the deck's symbols in a design ("neutral" is Snow Leopard): the design's
    /// stand-in, its own file, then the family's (Windows 95, or Mac OS 9.2's stop sign for Crash).
    static func symbolURL(design key: String, symbol: String, in folder: URL = themesFolder) -> URL? {
        let key = key == "neutral" ? "MacOSX-SnowLeopard" : key
        let mac = designs.first { $0.key == key }?.id.hasPrefix("com.retromac.apple") ?? true
        let file = { (path: String) -> URL in
            let parts = path.split(separator: "/")
            return folder.appendingPathComponent("\(parts[0]).retromactheme/icons/\(parts[1])")
        }
        let candidates = [stand[key]?[symbol], "\(key)/\(symbol).png",
                          mac ? (symbol == "defrag" ? "MacOS9-Classic/alert-stop.png" : "MacOSX-SnowLeopard/\(symbol).png") : "Windows95/\(symbol).png"]
        return candidates.compactMap { $0.map(file) }.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// PNG or JPEG bytes for the page: an app's icon in a design (the theme's mapping, else the app's
    /// own), a symbol, a theme's badge (its appIcon) or a design's wallpaper (large ones scaled down).
    static func image(design: String, kind: String, name: String) -> (Data, String)? {
        let key = design == "neutral" ? "MacOSX-SnowLeopard" : design
        let theme = designs.first { $0.key == key }.flatMap { ThemeManager.shared.theme(for: $0.id) }
        switch kind {
        case "symbol":
            return symbolURL(design: key, symbol: name).flatMap { try? Data(contentsOf: $0) }.map { ($0, "image/png") }
        case "app":
            if let u = theme?.iconURL(for: name), let d = try? Data(contentsOf: u) { return (d, u.pathExtension == "png" ? "image/png" : "image/jpeg") }
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: name) else { return nil }
            return png(NSWorkspace.shared.icon(forFile: url.path), side: 128).map { ($0, "image/png") }
        case "badge":   // `name` is any theme's stable id: a favourite's key
            guard let t = ThemeManager.shared.theme(for: name), let u = t.rootResource("appIcon.png") else { return nil }
            return (try? Data(contentsOf: u)).map { ($0, "image/png") }
        case "wall":
            guard let u = theme?.wallpaperURL(), let d = try? Data(contentsOf: u) else { return nil }
            if d.count < 400_000 { return (d, u.pathExtension.lowercased() == "png" ? "image/png" : "image/jpeg") }
            guard let img = NSImage(data: d), let jpg = jpeg(img, width: 1280) else { return nil }
            return (jpg, "image/jpeg")
        default: return nil
        }
    }

    private static func png(_ image: NSImage, side: Int) -> Data? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }

    private static func jpeg(_ image: NSImage, width: Int) -> Data? {
        let h = max(1, Int(CGFloat(width) * image.size.height / max(image.size.width, 1)))
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: width, height: h))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.7])
    }

    // MARK: The Mac's state (section 11.1, head and lamps)

    static let macName = Host.current().localizedName ?? "Mac"
    /// While a theme is switching, theme and effect commands wait (section 11.2).
    private static var busyUntil = Date.distantPast

    static func appName(_ bundleID: String) -> String? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") }
    }

    static func themeName(_ id: String) -> String? {
        designs.first { $0.id == id }?.name ?? ThemeManager.shared.theme(for: id).map { ThemeManager.displayName(for: $0.name) }
    }

    /// What the deck shows of the Mac right now: active theme (nil without one), effect (0 off,
    /// 1 whole screen, 2 wallpaper only), the app in front, a crash running, a rescue running, the
    /// layout with names, and whether a theme switch is still going on.
    static func state(layout: Layout) -> [String: Any] {
        let theme = AppSettings.shared.dockEnabled ? ThemeManager.shared.activeTheme : nil
        let active = AppDelegate.shared?.launcherShaderActive == true
        return [
            "mac": macName,
            "theme": theme?.stableID ?? NSNull(), "themeName": theme.map { themeName($0.stableID) ?? $0.name } ?? "macOS",
            "design": theme.flatMap { t in designs.first { $0.id == t.stableID }?.key } ?? "neutral",
            "effect": active ? (AppSettings.shared.shaderWallpaperOnly ? 2 : 1) : 0,
            "front": NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? NSNull(),
            "crash": !CrashDirector.shared.isIdle, "rescue": DesktopRescue.shared.isRunning, "busy": busyUntil > Date(),
            "v": layout.version,
            "apps": layout.apps.map { ["b": $0, "name": appName($0) ?? $0, "missing": appName($0) == nil] },
            "themes": layout.themes.map { id in ["id": id, "name": themeName(id) ?? id, "missing": ThemeManager.shared.theme(for: id) == nil] },
        ]
    }

    // MARK: Commands (section 11.2)

    enum Command: String { case app, theme, shader, wall, rescue, crash, crashEnd = "crashend" }

    /// Runs one command and says what happened, for the deck's status line. `crashStarted` is true
    /// when this call started a crash (the session that started it may end it).
    static func perform(_ command: Command, slot: Int, on: Bool, layout: Layout) -> (message: String, crashStarted: Bool) {
        let app = AppDelegate.shared
        switch command {
        case .app:
            guard layout.apps.indices.contains(slot) else { return ("Unbekannte Taste.", false) }
            let b = layout.apps[slot]
            guard let name = appName(b) else { return ("Diese App fehlt auf dem Mac. Am Mac neu zuordnen.", false) }
            AppLauncher.launchOrActivate(bundleID: b)   // the Finder of a Windows theme stays its Explorer
            return ("\(name) wird geöffnet.", false)
        case .theme:
            guard layout.themes.indices.contains(slot) else { return ("Unbekannte Taste.", false) }
            let id = layout.themes[slot]
            guard ThemeManager.shared.theme(for: id) != nil else { return ("Dieses Theme fehlt. Am Mac neu zuordnen.", false) }
            guard busyUntil < Date() else { return ("Das Theme wechselt noch.", false) }
            if AppSettings.shared.dockEnabled, ThemeManager.shared.activeTheme?.stableID == id { return ("\(themeName(id) ?? id) ist schon aktiv.", false) }
            busyUntil = Date().addingTimeInterval(3)
            app?.launcherActivateTheme(id)
            return ("\(themeName(id) ?? id) wird aktiviert.", false)
        case .shader, .wall:
            guard busyUntil < Date() else { return ("Das Theme wechselt noch.", false) }
            let active = app?.launcherShaderActive == true, wallpaper = AppSettings.shared.shaderWallpaperOnly
            let now = active ? (wallpaper ? 2 : 1) : 0, mode = command == .shader ? 1 : 2
            // The wanted state, not a toggle: a repeated request leaves the switch as it is.
            if on ? now == mode : now != mode { return (on ? "Schon an." : "Schon aus.", false) }
            if command == .shader { app?.launcherToggleShader() } else {
                guard LicenseManager.shared.isLicensed else { return ("Live Wallpaper braucht RetroMac Pro.", false) }
                app?.launcherToggleLiveWallpaper()
            }
            return (on ? (mode == 1 ? "Shader auf dem ganzen Bildschirm." : "Effekt nur auf dem Hintergrund.") : "Effekte aus.", false)
        case .rescue:
            if !CrashDirector.shared.isIdle { CrashDirector.shared.abort(.escape) }   // the rescue comes first
            DesktopRescue.shared.run()
            return ("Rescue Desktop läuft. Der Bericht erscheint am Mac.", false)
        case .crash:
            guard CrashDirector.shared.isIdle else { return ("Ein Crash läuft schon.", false) }
            guard CrashEra.current() != nil else { return ("Dieses Theme hat keine Crashes.", false) }
            return CrashDirector.shared.trigger(source: .manual) ? ("Crash läuft. Escape am Mac oder „Crash beenden“.", true) : ("Kein Crash verfügbar.", false)
        case .crashEnd:
            CrashDirector.shared.abort(.escape)
            return ("Crash beendet.", false)
        }
    }
}
