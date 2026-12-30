import AppKit
import CoreImage
import CoreText
import SkyLightBridge

final class ThemeManager {
    static let shared = ThemeManager()

    private(set) var availableThemes: [ThemeBundle] = []
    private(set) var activeTheme: ThemeBundle?
#if DEBUG
    /// The theme's data alone, for a test that draws one of its views: nothing on the Mac changes.
    func useForTesting(_ theme: ThemeBundle?) { activeTheme = theme }
#endif
    private let iconCache = NSCache<NSString, NSImage>()
    private var iconOverrides: [String: [String: String]] = [:]

    private let userThemesDir: URL
    private let defaults = UserDefaults.standard
    private let overridesKey = "dockThemeIconOverrides"
    private let wallpaperBackupKey = "savedWallpaperBackup"
    /// The user's own picture per screen AND Space (`WallpaperSpaces.key`). macOS sets a desktop
    /// picture only on the Space a screen is showing, so each Space has its own original, and a
    /// Space the user has not been back to since the theme went off is restored on the next visit.
    private var savedWallpapers: [String: URL] = [:]
    /// What each Space was given back in this run. macOS still names the theme's picture for about
    /// half a second after, and a pass in that moment must not take the Space for one without a backup.
    private var givenBack: [String: URL] = [:]
    /// Each Space's own picture as macOS's wallpaper store had it when this theme first set one,
    /// read before anything of ours went in. The fallback when a Space already shows one of our
    /// pictures the first time RetroMac sees it (one set on several Spaces at once, a session
    /// that ended early): that used to fall back to macOS's default picture on every such Space.
    private var storeOriginals: [String: URL]?

    /// `activeTheme` alone does not say so: a launch with the theme off loads the last one too.
    var themeIsOn: Bool { activeTheme != nil && AppSettings.shared.dockEnabled }

    /// Re-apply the wallpaper when the displays change.
    ///
    /// Nothing did this before, and the menu-bar tint depends on it: the strip is only painted on
    /// a screen that reports a menu bar, and `visibleFrame` reports none while a display
    /// configuration is still settling. A theme activated in that window got the untinted
    /// wallpaper and never revisited the question, so connecting or disconnecting a display made
    /// the tint quietly disappear until the theme was switched by hand.
    ///
    /// Debounced, because macOS sends several of these while a display comes up.
    private var screenChangeObserver: NSObjectProtocol?
    private var wallpaperReapplyWork: DispatchWorkItem?

    private func observeScreenChanges() {
        guard screenChangeObserver == nil else { return }
        screenChangeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            // With the theme off, a display that was away when it went still shows our picture:
            // back on, it gets its own.
            guard let self else { return }
            self.wallpaperReapplyWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                if self.themeIsOn { self.applyWallpaper() } else { self.restorePendingSpaces(displaySettling: true) }
            }
            self.wallpaperReapplyWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
        }
        // A Space the theme has not visited yet still shows the user's picture, and one visited
        // while the theme was on still shows ours after it went off. Both are only reachable
        // while that Space is on screen.
        spaceChangeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            // With the theme on chosen Spaces, ThemeSpaces sets the picture as part of its switch.
            // Once the theme is off (turned off, or Rescue Desktop) nothing does that any more,
            // and the Spaces it had dressed must still get their own pictures back here.
            guard let self, !(AppSettings.shared.themeOnChosenSpaces && self.themeIsOn) else { return }
            self.spaceWallpaperWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                // A Space the theme is kept off (ThemeSpaces) gets its own picture back like any other.
                if self.themeIsOn, ThemeSpaces.shared.showsThemeHere { self.applyWallpaper(spaceChange: true) }
                else if !self.savedWallpapers.isEmpty { self.restorePendingSpaces() }
            }
            self.spaceWallpaperWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
        }
    }
    private var spaceChangeObserver: NSObjectProtocol?
    private var spaceWallpaperWork: DispatchWorkItem?

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        userThemesDir = appSupport.appendingPathComponent("RetroMac/DockThemes")
        try? FileManager.default.createDirectory(at: userThemesDir, withIntermediateDirectories: true)
        iconOverrides = defaults.dictionary(forKey: overridesKey) as? [String: [String: String]] ?? [:]

        // Restore wallpaper backup from UserDefaults (crash-safe)
        if let dict = defaults.dictionary(forKey: wallpaperBackupKey) as? [String: String] {
            // One of the other RetroMac's pictures, kept as the user's by an older build, is not theirs.
            savedWallpapers = dict.compactMapValues { URL(string: $0) }
                .mapValues { WallpaperSpaces.isThemeFile($0) ? Self.systemDefaultWallpaper : $0 }
            if let live = skb_copy_space_uuids() as? [String] {
                savedWallpapers = WallpaperSpaces.pruned(savedWallpapers, liveSpaces: Set(live))
            }
            if !savedWallpapers.isEmpty {
                print("[Theme] Restored wallpaper backup: \(savedWallpapers.count) screens")
            }
        }

        reload()

        observeScreenChanges()
        WindowsAppearance.followReduceTransparency()
        // A dated Calendar tile turns over at midnight: the day is in its cache key, so a rebuild
        // is enough.
        NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { _ in
            NotificationCenter.default.post(name: .dockAppsChanged, object: nil)
        }
        // 10.2 – 10.4: the date comes and goes with Calendar itself.
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard self?.activeTheme?.config.dock.calendarDate == "running",
                      (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
                        == CalendarDockIcon.bundleID else { return }
                NotificationCenter.default.post(name: .dockAppsChanged, object: nil)
            }
        }
    }

    /// Whether the Calendar tile shows today's date right now (`dock.calendarDate`).
    private var calendarDated: Bool {
        switch activeTheme?.config.dock.calendarDate {
        case "always": return true
        case "running": return !NSRunningApplication.runningApplications(withBundleIdentifier: CalendarDockIcon.bundleID).isEmpty
        default: return false
        }
    }

    var userThemesDirectory: URL { userThemesDir }

    func reload(selectTheme: String? = nil) {
        var themes: [ThemeBundle] = []

        if let builtinURL = Bundle.main.resourceURL?.appendingPathComponent("Themes") {
            themes += loadThemes(from: builtinURL, builtIn: true)
        }

        themes += loadThemes(from: userThemesDir, builtIn: false)

        availableThemes = themes
        print("[Theme] Found \(themes.count) themes: \(themes.map { $0.name }.joined(separator: ", "))")

        let selector = selectTheme ?? AppSettings.shared.dockTheme
        if selector == "Mac OS 9.2" {
            // Former standalone Platinum theme — merged into Classic as a dock variant. Only the
            // side effect is applied here; the selector itself is remapped in `resolve`, and the
            // stored value is rewritten once by the id migration. reload() must stay WRITE-FREE
            // for dockTheme: its @Published sink calls reload() again, so writing here would make
            // every launch re-enter the whole theme switch (splash + window rebuild) twice.
            AppSettings.shared.macos9UseDock = true
        }
        activeTheme = Self.resolve(selector, in: themes)
            ?? Self.resolve("Maiks Favourite", in: themes)
            ?? Self.resolve("Mountain Lion", in: themes)
            ?? themes.first
        // reload() recreates every ThemeBundle from disk, which drops runtime config
        // overrides — re-apply them here (the dockTheme sink reloads on EVERY switch).
        applyDockVariants()
        registerThemeFonts()
        AppleMenuController.clearIconCache()
        ApplicationMenuController.clearIconCache()
        print("[Theme] Active: \(activeTheme?.name ?? "nil")")
    }

    /// Stored selectors from older releases that no longer match any theme's name. Kept in one
    /// place so both `resolve` and the id migration understand them identically.
    static let legacySelectorAliases: [String: String] = ["Mac OS 9.2": "Mac OS 9.2 Classic"]

    /// Resolve a stored selection to a theme. Manifest 2.0 stores a stable `id`; anything saved
    /// before that is a display name. Ids are matched FIRST so a theme cannot hijack another
    /// theme's selection by taking a name that happens to equal an id.
    static func resolve(_ selector: String, in themes: [ThemeBundle]) -> ThemeBundle? {
        let s = legacySelectorAliases[selector] ?? selector
        return themes.first(where: { $0.stableID == s })
            ?? themes.first(where: { $0.config.name == s })
    }

    /// Resolve against the currently loaded themes.
    func theme(for selector: String) -> ThemeBundle? { Self.resolve(selector, in: availableThemes) }

    private func loadThemes(from directory: URL, builtIn: Bool) -> [ThemeBundle] {
        let fm = FileManager.default
        guard let contents = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            return []
        }
        return contents
            .filter { $0.pathExtension == "retromactheme" }
            .compactMap { url in
                do {
                    let bundle = try ThemeBundle(url: url, isBuiltIn: builtIn)
                    if !ThemeBundle.satisfies(minAppVersion: bundle.config.minAppVersion) {
                        print("[Theme] Skipping \(url.lastPathComponent): it needs RetroMac \(bundle.config.minAppVersion ?? "?"), this is \(ThemeBundle.currentAppVersion)")
                        return nil
                    }
                    return bundle
                } catch {
                    print("[Theme] Failed to load \(url.lastPathComponent): \(error)")
                    return nil
                }
            }
    }

    /// Spaces off screen that still show one of the theme's pictures: macOS lets RetroMac change
    /// only the Space on screen, so they get theirs back only when shown while RetroMac runs.
    var otherSpacesWearingTheme: Int {
        let onScreen = Set(NSScreen.screens.map { wallpaperKey(for: $0) })
        return savedWallpapers.keys.filter { $0.contains("|") && !onScreen.contains($0) }.count
    }

    func clearActiveTheme() {
        storeOriginals = nil   // read again at the next theme's first picture
        activeTheme = nil
        iconCache.removeAllObjects()
        NotificationCenter.default.post(name: .dockThemeChanged, object: nil)
        print("[Theme] Active theme: none (disabled)")
    }

    /// Select a theme by display name (what the pickers hand us) or by stable id — both are
    /// resolved through `theme(for:)`. Whatever comes in, what gets STORED is the stable id, so a
    /// later rename of the theme cannot orphan the selection or its per-theme settings.
    /// Put the menu bar into the state the theme wants, BEFORE its wallpaper is rendered.
    ///
    /// The tinted menu-bar strip is painted into the wallpaper file, and whether it is painted at
    /// all depends on `hideMenuBar`. That flag used to be set from the `.dockThemeChanged`
    /// observer, which runs after the wallpaper has already been applied — so switching from a
    /// menu-bar-hiding theme (Windows) to a Mac theme rendered the UNTINTED file first, and only
    /// the delayed second pass produced the tinted one. That second `setDesktopImageURL` is a
    /// black flash, because macOS reloads the picture through black. Themes without a tinted bar
    /// never showed it, which is exactly why Windows 98 looked fine and Snow Leopard did not.
    func syncMenuBarVisibility() {
        // Only on a real change. The setter talks to System Events over AppleScript, so writing
        // an unchanged value cost a round trip on every theme switch and could re-trigger a
        // screen-parameter change, which is what schedules the delayed second wallpaper pass.
        let wanted = ShaderHiding.menuBarAway(theme: activeTheme?.config.hideMenuBarDefault ?? false, shader: ShaderHiding.menuBar)
        guard AppSettings.shared.hideMenuBar != wanted else { return }
        AppSettings.shared.hideMenuBar = wanted
    }

    /// Switch to `name`, with the theme's boot screen raised FIRST so none of the switch shows.
    ///
    /// Asynchronous in the covered case. No caller reads state back from this — they all set a
    /// theme and let the notifications carry the rest.
    /// `userPicked` false for the theme RetroMac brings back at launch.
    func setActiveTheme(name: String, applyWallpaper applyWP: Bool = true, userPicked: Bool = true) {
        if userPicked { userPickedAt = ProcessInfo.processInfo.systemUptime }
        let bundle = theme(for: name)
        // Another theme, or the theme turned on; not the same one applied again after an option.
        let switching = userPicked && (!AppSettings.shared.dockEnabled || bundle?.stableID != activeTheme?.stableID)
        let apply: () -> Void = { [weak self] in
            if switching, applyWP, !AppSettings.shared.dockOnly { MinimizedWindowTracker.shared.clearDesktop() }
            self?.activate(name: name, bundle: bundle, applyWallpaper: applyWP)
        }
        if applyWP, !AppSettings.shared.dockOnly, let bundle {
            SplashController.shared.cover(for: bundle, soft: switching, then: apply)
        } else {
            apply()
        }
    }

    private var userPickedAt: TimeInterval? { didSet { if let userPickedAt { lastUserPick = userPickedAt } } }
    /// When the user last picked a theme (system uptime); unlike `consumeUserPick` it stays.
    private(set) var lastUserPick: TimeInterval?

    /// Whether the user picked a theme in the last half minute (the boot screen included), once
    /// per pick: what the offer to restart the open apps waits for.
    func consumeUserPick() -> Bool {
        guard let at = userPickedAt, ProcessInfo.processInfo.systemUptime - at < 30 else { return false }
        userPickedAt = nil
        return true
    }

    private func activate(name: String, bundle: ThemeBundle?, applyWallpaper applyWP: Bool) {
        let key = bundle?.stableID ?? name
        AppSettings.shared.dockTheme = key
        // Each theme remembers its icon sizes; the classic Windows taskbar starts at Standard.
        AppSettings.shared.loadIconScales(forTheme: key, sizeSteps: bundle?.config.dock.taskbarProfile == "classic")
        activeTheme = bundle
        iconCache.removeAllObjects()
        registerThemeFonts()   // e.g. Chicago/Geneva for Mac OS 6 (process-scoped, idempotent)
        applyDockVariants()
        // "Dock only" mode skips the desktop wallpaper change (theme affects the dock only).
        syncMenuBarVisibility()
        if applyWP { applyWallpaper() } else { restoreWallpapers() }
        NotificationCenter.default.post(name: .dockThemeChanged, object: nil)
        print("[Theme] Active theme: \(name)")

        // Auto-apply system icons if enabled
        if AppSettings.shared.applySystemIcons {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.applyIconsToSystem()
            }
        }
    }

    /// Apple-OS family themes — shown as "Mac OS …".
    /// The groups theme lists show, in this order: the menu's Themes submenu and the Setup
    /// Assistant.
    static let categories = ["Apple", "Windows", "Unix, Amiga & Atari", "What if", "Other"]

    static func category(of theme: ThemeBundle) -> String {
        // The manifest's own family first: an Apple theme is under Apple whatever it is called
        // ("System 7.1 (authentic)" matched none of the name rules below).
        switch theme.config.family?.id {
        case "apple": return "Apple"
        case "microsoft", "windows": return "Windows"
        case "be", "ibm", "sgi", "amiga", "sun", "qnx", "next", "kde", "atari": return "Unix, Amiga & Atari"
        case "concept": return "What if"
        case .some: return "Other"
        case nil: break
        }
        let n = theme.name.lowercased()
        // Check Unix, Amiga & Atari first so "BeOS Classic" isn't caught by the Apple "classic" rule.
        if n.contains("beos") || n.contains("os/2") || n.contains("warp") || n.contains("sgi")
            || n.contains("irix") || n.contains("amiga") || n.contains("workbench") || n.contains("atari") { return "Unix, Amiga & Atari" }
        if n.contains("mac os") || n.contains("aqua") || n.contains("snow leopard")
            || n.contains("mountain lion") || n.contains("mavericks") || n.contains("platinum") || n.contains("classic") { return "Apple" }
        if n.contains("windows") { return "Windows" }
        return "Other"
    }

    /// The theme `id` works like (`DockThemeConfig.hostID`), for the lists kept by theme id.
    static func hostID(_ id: String?) -> String? {
        guard let id else { return nil }
        if let on = shared.activeTheme?.config, on.id == id { return on.hostID }
        return shared.theme(for: id)?.config.hostID ?? id
    }

    static func isMacOSTheme(_ name: String) -> Bool {
        let n = name.lowercased()
        return n.hasPrefix("mac os") || n == "mountain lion" || n == "mavericks" || n == "snow leopard"
    }

    /// "100 %" themes — the fully-realised, full-chrome specials that carry the 💯 marker,
    /// one consistent badge across every OS family (Mac OS, Windows, BeOS Classic, Maiks
    /// Favourite, Futurama).
    static func isCrowned(_ name: String) -> Bool {
        if (shared.activeTheme?.name == name ? shared.activeTheme : shared.theme(for: name))?.config.family?.id == "concept" { return false }   // a desktop that never was has no badge
        let n = name.lowercased()
        return isMacOSTheme(name)
            || n.contains("windows xp") || n.contains("windows 98") || n.contains("windows 95") || n.contains("windows me") || n.contains("windows nt") || n.contains("windows 2000")
            || (n.contains("beos") && n.contains("classic"))
            || n.contains("maiks favourite")
            || n.contains("rhapsody")
            || n.contains("futurama")
    }

    /// User-facing theme name: "100 %" themes get a 💯 marker AFTER the name; the Mac OS
    /// family also gets a full "Mac OS …" name. Internal names are unchanged (display only).
    static func displayName(for name: String, marker: Bool = true) -> String {
        var s = name
        switch name {
        case "Mountain Lion":      s = "Mac OS Mountain Lion"
        case "Mavericks":          s = "Mac OS Mavericks"
        case "Snow Leopard":       s = "Mac OS Snow Leopard"
        case "Mac OS 9.2 Classic": s = "Mac OS System 9"
        case "Mac OS 6 classic":   s = "Apple System 6"
        default: break
        }
        return marker && isCrowned(name) ? s + " 💯" : s
    }

    /// Youngest era first: newest release year at the top, a theme without one at the end,
    /// equal years by name.
    static func byAge(_ themes: [ThemeBundle]) -> [ThemeBundle] {
        themes.sorted { a, b in
            let ya = a.config.release?.year ?? Int.min, yb = b.config.release?.year ?? Int.min
            return ya != yb ? ya > yb : a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    /// The logo an Apple or a Windows theme shows before its name in the menu, instead of any 💯.
    /// Nil for every other theme, which keeps the 💯 (or nothing).
    static func familyLogo(for theme: ThemeBundle) -> NSImage? {
        let img: NSImage?
        switch category(of: theme) {
        case "Apple": img = NSImage(systemSymbolName: "apple.logo", accessibilityDescription: "Apple")
        case "Windows": img = Bundle.main.image(forResource: "windows_logo").map { i in i.accessibilityDescription = "Windows"; return i }
        default: img = nil
        }
        img?.isTemplate = true
        img?.size = NSSize(width: 14, height: 14)
        return img
    }

    /// The flyout's Quick Access tabs: Apple, Windows, the desktops that never were, and everything else.
    static func quickAccessTab(of theme: ThemeBundle) -> String {
        switch category(of: theme) { case "Apple": return "Apple"; case "Windows": return "Windows"; case "What if": return "What if"; default: return "Various" }
    }

    /// Per-theme dock variants ("Dock instead of Control Strip" options).
    func applyDockVariants() { activeTheme.map { applyDockVariants(to: $0) } }
    /// The settings a theme's variant hangs on; Settings' preview passes its draft's.
    struct DockVariants: Equatable {
        var win98Scheme = AppSettings.shared.win98Scheme
        var macos6Dock = AppSettings.shared.macos6UseDock, macos9Dock = AppSettings.shared.macos9UseDock, beosDock = AppSettings.shared.beosUseDock
    }
    func applyDockVariants(to t: ThemeBundle, _ v: DockVariants = .init()) {
        switch t.baseConfig.name {
        case "Mac OS 6 classic":      applyMacOS6DockVariant(t, v)
        case "Mac OS 9.2 Classic":    applyMacOS9DockVariant(t, v)
        case "BeOS":                  applyBeOSDockVariant(t, v)
        case "Windows 98":            applyWin98PlusVariant(t, v)
        default: break
        }
    }

    /// Windows 98 Plus! scheme: recolour the chrome + swap wallpaper/desktop icons via a runtime
    /// config override (cursors are handled by CursorThemeManager reading the same setting). The
    /// default scheme ("") clears the override → the built-in navy Windows 98 look.
    private func applyWin98PlusVariant(_ t: ThemeBundle, _ v: DockVariants) {
        guard let scheme = Win98Scheme.byID[v.win98Scheme] else {
            t.setConfigOverride(nil); return
        }
        var c = t.baseConfig
        c.chromeColors = scheme.colors
        if let face = scheme.colors.face, !face.isEmpty { c.dock.backgroundColor = face }   // recolour the taskbar
        if let wp = scheme.wallpaper {
            c.wallpaper = wp
            c.wallpapers = [DockThemeConfig.WallpaperOption(name: scheme.display, file: wp)]
        }
        if var icons = c.desktopIcons {
            for i in icons.indices {
                switch icons[i].name {
                case "My Computer": if let x = scheme.iconComputer { icons[i].icon = x }
                case "Recycle Bin":
                    if let e = scheme.iconRecycleEmpty { icons[i].icon = e }
                    if let f = scheme.iconRecycleFull { icons[i].iconFull = f }
                default: break
                }
            }
            c.desktopIcons = icons
        }
        t.setConfigOverride(c)
    }

    /// BeOS option: use the regular RetroMac dock instead of the classic Deskbar panel
    /// (the merged-in former "BeOS Classic"). Off (default) keeps the Deskbar (base config).
    private func applyBeOSDockVariant(_ t: ThemeBundle, _ v: DockVariants) {
        guard v.beosDock else { t.setConfigOverride(nil); return }   // Deskbar (base)
        var c = t.baseConfig
        c.dock.dockStyle = nil               // regular bottom dock, not the Deskbar
        c.dock.height = 56
        c.dock.iconSize = 40
        c.dock.padding = 6
        c.dock.spacing = 6
        c.dock.cornerRadius = 0
        c.dock.orientation = "horizontal"
        c.dock.position = "bottom"
        c.dock.alignment = "left"
        c.dock.edgeOffset = 4
        c.dock.backgroundColor = "#D8D8D8FF"
        c.dock.backgroundGradientTop = nil
        c.dock.backgroundGradientBottom = nil
        c.dock.borderColor = "#404040FF"
        c.dock.borderWidth = 1
        c.dock.bevelTopColor = "#FFFFFFFF"
        c.dock.bevelBottomColor = "#808080FF"
        c.dock.bevelWidth = 1
        c.dock.shadowEnabled = false
        c.dock.magnification = false
        c.dock.showTrash = true
        c.dock.showGrip = true
        t.setConfigOverride(c)
    }

    /// Mac OS 9 Classic option: the Platinum dock of the former "Mac OS 9.2" theme
    /// (merged in) instead of the Control Strip.
    private func applyMacOS9DockVariant(_ t: ThemeBundle, _ v: DockVariants) {
        guard v.macos9Dock else { t.setConfigOverride(nil); return }
        var c = t.baseConfig
        c.dock.dockStyle = nil               // real dock, not the Control Strip
        c.dock.height = 52
        c.dock.iconSize = 32
        c.dock.padding = 10
        c.dock.spacing = 6
        c.dock.cornerRadius = 0
        c.dock.alignment = "left"
        c.dock.backgroundColor = "#CCCCCCFF"
        c.dock.backgroundGradientTop = nil
        c.dock.backgroundGradientBottom = nil
        c.dock.borderColor = "#000000FF"
        c.dock.borderWidth = 1
        c.dock.bevelTopColor = "#FFFFFFFF"
        c.dock.bevelBottomColor = "#888888FF"
        c.dock.bevelWidth = 2
        c.dock.shadowEnabled = false
        c.dock.shadowColor = "#00000000"
        c.dock.shadowRadius = 0
        c.dock.shelfStyle = nil
        c.dock.magnification = false
        c.icon.hoverScale = 1.08
        c.indicator.style = "square"
        c.indicator.color = "#000000"
        c.indicator.size = 4
        c.indicator.offset = 6
        t.setConfigOverride(c)
    }

    /// Mac OS 6 option: replace the Control Strip with a Mountain-Lion-style dock —
    /// same 3D glass shelf as Snow Leopard, but in desaturated grays; the theme's
    /// monochrome icon pipeline keeps every icon B/W.
    private func applyMacOS6DockVariant(_ t: ThemeBundle, _ v: DockVariants) {
        guard v.macos6Dock else { t.setConfigOverride(nil); return }
        var c = t.baseConfig
        c.dock.dockStyle = nil               // normal dock, not the Control Strip
        // 2D Mountain-Lion dock layout, styled lo-fi System 6: solid light gray, hard
        // square corners, plain black border — no transparency, no gloss.
        c.dock.height = 68
        c.dock.iconSize = 52                 // unified base across all real-dock themes
        c.dock.padding = 14
        c.dock.spacing = 6
        c.dock.cornerRadius = 0
        c.dock.alignment = "center"
        c.dock.backgroundColor = "#DDDDDDFF"
        c.dock.backgroundGradientTop = nil
        c.dock.backgroundGradientBottom = nil
        c.dock.shelfLineColor = nil
        c.dock.borderColor = "#000000FF"
        c.dock.borderWidth = 1
        c.dock.shadowEnabled = false
        c.dock.shadowColor = "#00000000"
        c.dock.shadowRadius = 0
        c.dock.bevelTopColor = "#FFFFFFFF"
        c.dock.bevelBottomColor = "#888888FF"
        c.dock.bevelWidth = 1
        c.dock.shelfStyle = nil              // flat 2D panel
        c.dock.magnification = true
        c.dock.magnificationScale = 1.8
        c.dock.showTrash = true
        c.icon.renderStyle = "smooth"
        c.indicator.style = "dot"
        c.indicator.color = "#000000DD"      // black dot on the light panel
        c.indicator.size = 5
        c.indicator.offset = 4
        t.setConfigOverride(c)
    }

    /// Register any fonts bundled in the theme's `fonts/` folder (process scope, so the
    /// theme's widgets/labels can use e.g. "Chicago" without installing system-wide).
    /// The boot picture asks for its own theme, which is not the active one yet.
    func registerThemeFonts(of theme: ThemeBundle? = nil) {
        guard let theme = theme ?? activeTheme else { return }
        let dir = theme.url.appendingPathComponent("fonts")
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        for f in files where ["ttf", "otf"].contains(f.pathExtension.lowercased()) {
            CTFontManagerRegisterFontsForURL(f as CFURL, .process, nil)   // already-registered → harmless error
        }
    }

    /// Last-resort desktop picture when a screen has no recoverable original. Anything is better
    /// than leaving the user stuck on a retro theme wallpaper they cannot get rid of.
    static var systemDefaultWallpaper: URL {
        let candidates = [
            "/System/Library/CoreServices/DefaultDesktop.heic",
            "/System/Library/Desktop Pictures/Ventura Graphic.heic",
            "/System/Library/Desktop Pictures/Monterey Graphic.heic",
        ]
        for p in candidates where FileManager.default.fileExists(atPath: p) {
            return URL(fileURLWithPath: p)
        }
        return URL(fileURLWithPath: "/System/Library/CoreServices/DefaultDesktop.heic")
    }

    /// Where `tiledWallpaperURL` caches its pre-rendered pattern tiles.
    /// Why the menu-bar strip did or did not happen, per screen, from the last run.
    ///
    /// It was a single variable inside the per-screen loop, so it always reported whatever the
    /// LAST screen did — on a Mac with a second display that has no menu bar, it always said the
    /// strip had not been drawn even when it had. And it only ever went to stdout, which is why
    /// "the setting is there and does nothing" was not answerable. Complete the look ▸ Desktop shows it.
    private(set) static var lastMenuBarTintNote = "not attempted yet"

    private static var tiledWallpaperDir: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("RetroMac/TiledWallpapers", isDirectory: true)
    }

    // MARK: Wallpaper cache housekeeping
    //
    // Every rendered wallpaper is kept under a name that encodes all it depends on — theme,
    // picture, screen size, menu-bar height, bar colours — and nothing was ever deleted: each new
    // display, notch or colour gave a new 1–4 MB file for good (128 MB on a development Mac).
    //
    // A file may still be on screen somewhere — also on another Space, where macOS keeps showing
    // what was set there last — and deleting a picture that is shown leaves that desktop blank.
    // So each use is noted (in the defaults, `wallpaperCacheUsage`: touching the file itself
    // could make macOS reload a picture it shows, which goes through black), and only files
    // unused for two weeks go, or, over the size limit, the longest unused first; nothing used
    // in the last day, and nothing set by this run, is deleted.

    static let wallpaperCacheMaxAge: TimeInterval = 14 * 24 * 3600
    static let wallpaperCacheMaxBytes = 60 * 1024 * 1024
    static let wallpaperCacheGrace: TimeInterval = 24 * 3600

    struct CachedWallpaper: Equatable { let path: String; let bytes: Int; let lastUsed: Date }

    /// The files to delete: unused past `maxAge`, then — while the rest is over `maxBytes` —
    /// the longest unused, but never one in `inUse` or used within `grace`.
    static func wallpaperCacheVictims(_ files: [CachedWallpaper], inUse: Set<String>, now: Date,
                                      maxAge: TimeInterval = wallpaperCacheMaxAge,
                                      maxBytes: Int = wallpaperCacheMaxBytes,
                                      grace: TimeInterval = wallpaperCacheGrace) -> [String] {
        let removable = files.filter { !inUse.contains($0.path) && now.timeIntervalSince($0.lastUsed) > grace }
        var victims = Set(removable.filter { now.timeIntervalSince($0.lastUsed) > maxAge }.map(\.path))
        var total = files.filter { !victims.contains($0.path) }.reduce(0) { $0 + $1.bytes }
        for f in removable.sorted(by: { $0.lastUsed < $1.lastUsed }) where total > maxBytes && !victims.contains(f.path) {
            victims.insert(f.path)
            total -= f.bytes
        }
        return files.map(\.path).filter { victims.contains($0) }
    }

    private static let wallpaperUsageKey = "wallpaperCacheUsage"

    /// A cached file was served again: it counts as used now.
    private static func markUsed(_ url: URL) {
        var usage = UserDefaults.standard.dictionary(forKey: wallpaperUsageKey) as? [String: Double] ?? [:]
        usage[url.lastPathComponent] = Date().timeIntervalSince1970
        UserDefaults.standard.set(usage, forKey: wallpaperUsageKey)
    }

    private var lastWallpaperPrune = Date.distantPast

    /// Tidy the cache off the main thread, at most every ten minutes. What this run has set on
    /// the screens is protected by name (asking macOS what it shows costs a second of main
    /// thread — see `lastSetWallpaper`).
    private func pruneWallpaperCacheSoon() {
        guard Date().timeIntervalSince(lastWallpaperPrune) > 600 else { return }
        lastWallpaperPrune = Date()
        let inUse = Set(lastSetWallpaper.values.map { $0.standardizedFileURL.path })
        let dir = Self.tiledWallpaperDir
        let usage = UserDefaults.standard.dictionary(forKey: Self.wallpaperUsageKey) as? [String: Double] ?? [:]
        DispatchQueue.global(qos: .utility).async {
            let fm = FileManager.default
            let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
            guard let urls = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys) else { return }
            let files: [CachedWallpaper] = urls.filter { $0.pathExtension == "png" }.compactMap { u in
                guard let v = try? u.resourceValues(forKeys: Set(keys)) else { return nil }
                // Last used: the last noted use, or when it was made (written once, never touched).
                let made = v.contentModificationDate ?? .distantPast
                let used = usage[u.lastPathComponent].map { Date(timeIntervalSince1970: $0) } ?? .distantPast
                return CachedWallpaper(path: u.standardizedFileURL.path, bytes: v.fileSize ?? 0, lastUsed: max(made, used))
            }
            let victims = Self.wallpaperCacheVictims(files, inUse: inUse, now: Date())
            for path in victims { try? fm.removeItem(atPath: path) }
            // Forget the uses of files that are gone — read afresh on main, so a use noted
            // meanwhile is not lost.
            let present = Set(files.map { URL(fileURLWithPath: $0.path).lastPathComponent })
                .subtracting(victims.map { URL(fileURLWithPath: $0).lastPathComponent })
            DispatchQueue.main.async {
                let now = UserDefaults.standard.dictionary(forKey: Self.wallpaperUsageKey) as? [String: Double] ?? [:]
                let gone = Set(usage.keys).subtracting(present)   // known at the scan and not on disk now
                if !gone.isEmpty { UserDefaults.standard.set(now.filter { !gone.contains($0.key) }, forKey: Self.wallpaperUsageKey) }
            }
            if !victims.isEmpty {
                let freed = files.filter { victims.contains($0.path) }.reduce(0) { $0 + $1.bytes }
                print("[Theme] Wallpaper cache: removed \(victims.count) file(s), \(freed / 1_048_576) MB")
            }
        }
    }

    /// Is this desktop picture one RetroMac put there (a theme's own file, or a rendered tile)?
    /// Such a URL must NEVER be snapshotted as the user's "original" — doing so is how a screen
    /// ends up permanently stuck on a theme wallpaper with nothing left to restore.
    private func isOwnWallpaper(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        if path.hasPrefix(Self.tiledWallpaperDir.standardizedFileURL.path + "/") || WallpaperSpaces.isThemeFile(url) { return true }
        return availableThemes.contains { path.hasPrefix($0.url.standardizedFileURL.path + "/") }
    }

    /// A screen identifier that survives sleep, reconnects and reboots. `displayID` is handed out
    /// by the window server per session, so keying the wallpaper backup by it silently orphaned
    /// the entry whenever an external display was re-enumerated — the restore then found nothing
    /// for that screen and left the theme wallpaper in place.
    private func screenKey(for screen: NSScreen) -> String {
        let displayID = screen.displayID
        if let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue(),
           let str = CFUUIDCreateString(nil, uuid) as String? {
            return str
        }
        return "displayID:\(displayID)"   // last resort — better than nothing
    }

    /// The backup key of what `screen` shows now: the screen plus its current Space.
    private func wallpaperKey(for screen: NSScreen) -> String {
        WallpaperSpaces.key(screen: screenKey(for: screen),
                            space: screen.displayUUID.flatMap { skb_copy_current_space_uuid($0 as CFString) as String? })
    }

    /// A full-screen app's Space has no desktop picture to set or restore.
    private func showsFullscreenSpace(_ screen: NSScreen) -> Bool {
        screen.displayUUID.map { skb_display_shows_fullscreen_space($0 as CFString) } ?? false
    }

    /// `spaceChange`: only the picture of a Space just switched to. The appearance, cursor,
    /// Terminal and Finder were already set for the theme, and they are the same on every Space.
    func applyWallpaper(spaceChange: Bool = false) {
        if NSClassFromString("XCTestCase") != nil { return }   // tests leave the user's Mac alone: a Space switch or a display change during one gets here
        // Announced lazily, immediately before the first screen that actually changes, and never
        // more than once per pass.
        //
        // Two reasons it cannot be posted unconditionally at the top. It freezes anything showing
        // a live copy of the desktop for 1.2s, and applyWallpaper runs several times over one
        // theme switch (the theme grid, the menu-bar visibility change it triggers, the desktop
        // icon rebuild), so the shaded desktop would sit frozen for seconds. And a pass that
        // changes nothing must not claim the picture is about to change.
        var announced = false
        func announceChange() {
            guard !announced else { return }
            announced = true
            NotificationCenter.default.post(name: .desktopPictureWillChange, object: nil)
        }
        // No theme picture: hand the desktop back (on a Space switch only this Space's picture).
        func noThemePicture() {
            if spaceChange { restorePendingSpaces(); return }
            announceChange()
            restoreWallpapers()
        }
        guard let theme = activeTheme else { return noThemePicture() }
        // A Space the theme is kept off (ThemeSpaces) keeps its own picture and the system's
        // cursor, whichever way this pass came: a Space switch, a theme switch, or the display
        // change that showing the Mac's Dock and menu bar there sets off.
        let here = ThemeSpaces.shared.showsThemeHere
        if !here { restorePendingSpaces() }
        func applyLook() {
            AppearanceAdapter.apply(for: theme.config)
            if here { CursorThemeManager.shared.apply(for: theme.config) }
            TerminalThemer.apply(forThemeNamed: theme.config.name)
            SystemTweaksAdapter.apply(for: theme.config, isBuiltIn: theme.isBuiltIn)   // "Classic Finder" defaults tweaks (opt-in, built-in themes only)
            NotchHider.sync()
        }
        // "Keep my wallpaper": the theme leaves the desktop picture alone — a live-wallpaper app
        // or macOS's own dynamic one stays — and one of ours still showing goes. Every other
        // pass (a setting, a display, a Space) used to put the theme's picture back over it.
        if AppSettings.shared.themeWallpaperOverrides[theme.stableID] == Self.ownWallpaper {
            restorePendingSpaces()
            if !spaceChange { applyLook() }
            return
        }
        // Highest priority: a custom wallpaper picked via "Browse…" (absolute path)
        let wpURL: URL
        if let customPath = AppSettings.shared.themeCustomWallpaper[theme.stableID],
           FileManager.default.fileExists(atPath: customPath) {
            wpURL = URL(fileURLWithPath: customPath)
        } else if let overrideFile = AppSettings.shared.themeWallpaperOverrides[theme.stableID] {
            if let overrideURL = theme.rootResource(overrideFile) {
                wpURL = overrideURL
            } else if let fallback = theme.wallpaperURL() {
                wpURL = fallback
            } else {
                return noThemePicture()
            }
        } else if let defaultURL = theme.wallpaperURL() {
            wpURL = defaultURL
        } else {
            return noThemePicture()
        }
        let ws = NSWorkspace.shared
        // Tiled either for the whole theme (System 6, NeXTSTEP) or for this one option (the
        // Windows 95 patterns next to the Clouds photograph).
        let isTiled = theme.config.wallpaperTiled == true
            || theme.config.wallpapers?.first { $0.file == wpURL.lastPathComponent }?.tiled == true
        // Why the menu-bar strip did or did not happen. "It is on and I do not see it" was not
        // answerable before: every step that could swallow it failed silently.
        var tintNotes: [String] = []
        var changed = 0
        // Each display by its own Space: with "Displays have separate Spaces", the second
        // display shows a Space of its own, and when the theme is on chosen Spaces only it must
        // not get the theme's picture there. It did — following the main display — and, its own
        // picture being a colour and no file, got macOS's default back when the theme went off.
        let settings = AppSettings.shared
        func themedHere(_ screen: NSScreen) -> Bool {
            guard settings.themeOnChosenSpaces, screen != (NSScreen.primaryDisplay ?? NSScreen.screens.first) else { return here }
            let space = screen.displayUUID.flatMap { skb_copy_current_space_uuid($0 as CFString) as String? }
            return ThemeSpaces.showsTheme(chosenOnly: true, chosen: settings.themeSpaces, current: space) || (here && space == ThemeSpaces.currentSpace)
        }
        for screen in NSScreen.screens where themedHere(screen) && !showsFullscreenSpace(screen) {
            // Pattern-tile wallpapers (e.g. System 6 8×8): setDesktopImageURL has no tiling
            // mode, so pre-render the tile to this screen's exact pixel size. Only for
            // theme-bundled files — a custom "Browse…" wallpaper is never tiled.
            var finalURL = wpURL
            if isTiled, wpURL.path.hasPrefix(theme.url.path),
               let tiled = tiledWallpaperURL(tile: wpURL, for: screen, themeName: theme.name) {
                finalURL = tiled
            }
            let position = AppSettings.shared.themeWallpaperPosition[theme.stableID] ?? "fit"
            if theme.config.hasWindowsDesktop, position != "fill",
               let laid = positionedWallpaperURL(wpURL, for: screen, position: position, themeName: theme.name) {
                finalURL = laid
            }
            // Menu-bar tint: paint the strip into the copy that actually gets set. Only Apple
            // themes get one — see `menuBarStyle(for:)` — and never while the bar is hidden.
            if !AppSettings.shared.menuBarTint {
                tintNotes.append("\(screen.localizedName): off in settings")
            } else if AppSettings.shared.hideMenuBar {
                tintNotes.append("\(screen.localizedName): the menu bar is hidden")
            } else if Self.menuBarStyle(for: theme.config) == nil {
                tintNotes.append("\(screen.localizedName): \(theme.name) has no Mac menu bar")
            } else if SecondaryMenuBarCover.wanted(theme.config, isBuiltIn: theme.isBuiltIn),
                      screen != (NSScreen.primaryDisplay ?? NSScreen.screens.first) {
                // Its bar is solid under Reduce Transparency: covered with the picture's own top.
                tintNotes.append("\(screen.localizedName): covered, as a second display had no bar")
            } else if menuBarHeight(of: screen) <= 0 {
                tintNotes.append("\(screen.localizedName): macOS reports no menu bar there")
            } else if let style = Self.menuBarStyle(for: theme.config),
                      let tinted = tintedWallpaperURL(source: finalURL, for: screen,
                                                      themeName: theme.name, style: style) {
                finalURL = tinted
                tintNotes.append("\(screen.localizedName): applied")
            } else {
                tintNotes.append("\(screen.localizedName): could not be rendered")
            }
            let screenKey = wallpaperKey(for: screen)
            // Only capture the ORIGINAL once, and never capture one of OUR OWN wallpapers as the
            // "original" — not just the exact file we are about to set, but any theme file or
            // rendered tile. Capturing one of ours is how a screen got stranded: the backup then
            // pointed at a theme image, so "restore" put the theme wallpaper back for good.
            if storeOriginals == nil { storeOriginals = WallpaperStore.originals(isOwn: isOwnWallpaper) }
            if savedWallpapers[screenKey] == nil {
                let current = ws.desktopImageURL(for: screen)
                if let current, isOwnWallpaper(current), let stored = storeOriginals?[screenKey] {
                    savedWallpapers[screenKey] = stored
                    print("[Theme] Original wallpaper for \(screenKey) taken from macOS's wallpaper store: \(stored.path)")
                } else if let current, !isOwnWallpaper(current) {
                    savedWallpapers[screenKey] = current
                    print("[Theme] Saved original wallpaper for screen \(screenKey) (\(screen.localizedName)): \(current.path)")
                } else if let older = WallpaperSpaces.original(for: screenKey, in: savedWallpapers) {
                    // Ours already, set by a build that kept one original per screen: that one.
                    savedWallpapers[screenKey] = older
                } else {
                    // No recoverable original (screen already shows one of ours, or macOS reports
                    // nothing). Remember that explicitly so the restore can still get the screen
                    // OFF our wallpaper instead of leaving it there forever.
                    savedWallpapers[screenKey] = Self.systemDefaultWallpaper
                    print("[Theme] No original wallpaper for screen \(screenKey) (\(screen.localizedName)) — will fall back to the system default on restore (was \(current?.path ?? "nil"))")
                }
                persistWallpaperBackup()   // crash-safe: back up the original BEFORE overwriting it
            }
            // Setting the same picture again is NOT free: macOS reloads it, and the reload goes
            // through black. A single theme switch calls applyWallpaper more than once, so the
            // later passes were the black flash the user sees BETWEEN two correct wallpapers.
            // Both rendered variants above cache by a filename that encodes everything that can
            // change the image (theme, source, size, menu-bar height, tint style), so an equal
            // URL really does mean an equal picture.
            if lastSetWallpaper[screenKey]?.standardizedFileURL.path == finalURL.standardizedFileURL.path {
                continue
            }
            announceChange()
            // Remembered only when it took: a failed set must be tried again by the next pass,
            // not skipped as already done.
            do {
                try ws.setDesktopImageURL(finalURL, for: screen, options: [:])
                lastSetWallpaper[screenKey] = finalURL
                changed += 1
            } catch {
                print("[Theme] Could not set the wallpaper on \(screen.localizedName): \(error.localizedDescription)")
            }
        }
        persistWallpaperBackup()
        pruneWallpaperCacheSoon()
        if spaceChange { return }
        print("[Theme] Wallpaper set on \(changed) of \(NSScreen.screens.count) screen(s): \(wpURL.lastPathComponent) — menu-bar tint — \(tintNotes.joined(separator: "; "))")
        Self.lastMenuBarTintNote = tintNotes.joined(separator: ", ")
        applyLook()
        SecondaryMenuBarCover.shared.sync()
    }

    /// `themeWallpaperOverrides` value for "keep my own wallpaper".
    static let ownWallpaper = "__own__"

    /// Renders a small pattern tile edge-to-edge at the screen's pixel size (1 tile pixel
    /// = 1 point, crisp nearest-neighbour) and caches the PNG in Application Support.
    /// The height of `screen`'s menu bar, or 0 when it is not showing (auto-hidden, or a
    /// secondary display without one).
    /// The last height each screen reported a menu bar at, so a momentary zero cannot undo a
    /// strip that was already correct.
    /// What we last set on each screen, so a redundant set can be skipped without asking the
    /// system what is currently shown.
    ///
    /// Asking cost over a second: `NSWorkspace.desktopImageURL(for:)` is a synchronous IPC round
    /// trip to the Dock process (`_CoreDockCopyDesktopForDisplayAndSpace`), and `sample` measured
    /// 1034 ms of main-thread time inside it during a single theme switch — half of everything the
    /// main thread did in 30 seconds. Skipping a redundant set is worth a dictionary lookup, not a
    /// second of frozen UI.
    ///
    /// Cleared whenever we hand the desktop back, so the next apply cannot skip on a stale entry.
    private var lastSetWallpaper: [String: URL] = [:]

    /// The picture RetroMac set on `screen`'s current Space, nil when it set none (the user's own
    /// is kept). Asks nothing of the Dock: see above.
    func shownWallpaper(on screen: NSScreen) -> URL? { lastSetWallpaper[wallpaperKey(for: screen)] }

    private var knownMenuBarHeight: [String: CGFloat] = [:]

    func menuBarHeight(of screen: NSScreen) -> CGFloat {
        let inset = screen.frame.maxY - screen.visibleFrame.maxY
        let key = screenKey(for: screen)
        if inset > 1 {
            knownMenuBarHeight[key] = inset
            return inset
        }
        // `visibleFrame` reports no menu bar while a display configuration is settling, and this
        // runs on every display change. Reading that as "this screen has no menu bar" meant a
        // sleep, a resolution change or a monitor being plugged in re-applied the UNTINTED
        // wallpaper over a correct one — the tint did not fail to appear, it was taken away
        // afterwards. A screen that has ever had a menu bar keeps its height for the session.
        // Nothing remembered for this screen yet — the first theme switch of a session that
        // starts on a menu-bar-hiding theme lands here. AppKit's own menu bar height is the right
        // answer on every display without a notch, and being a few points short for one pass is
        // better than rendering no strip and then correcting it with a black flash.
        // `visibleFrame` also lags behind in a running app when the bar comes back after being
        // hidden (a Windows theme handing over to a Mac one): the window server's own menu-bar
        // window already has it. Without this a display without a notch got no strip.
        if let bar = Self.menuBarWindowHeight(on: screen) {
            knownMenuBarHeight[key] = bar
            return bar
        }
        return knownMenuBarHeight[key] ?? NSApp.mainMenu?.menuBarHeight ?? 0
    }

    /// The height of the window server's menu-bar window across the top of `screen`, if it is up.
    /// How tall a bar must be to cover the Mac's: visibleFrame leaves the bar's last point out on a
    /// display with a notch (32 against the bar's 33 under macOS 27), and that point showed as a
    /// light line under RetroMac's own bars.
    static func macMenuBarCover(on screen: NSScreen) -> CGFloat {
        max(22, screen.frame.maxY - screen.visibleFrame.maxY, menuBarWindowHeight(on: screen) ?? 0)
    }

    static func menuBarWindowHeight(on screen: NSScreen) -> CGFloat? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]],
              let primaryTop = NSScreen.screens.first?.frame.maxY else { return nil }
        let level = Int(CGWindowLevelForKey(.mainMenuWindow))
        let top = primaryTop - screen.frame.maxY          // the screen's top edge in window-server coordinates
        for w in list where (w[kCGWindowLayer as String] as? Int) == level
            && (w[kCGWindowOwnerName as String] as? String) == "Window Server" {
            var b = CGRect.zero
            guard let d = w[kCGWindowBounds as String] as? NSDictionary,
                  CGRectMakeWithDictionaryRepresentation(d, &b) else { continue }
            if abs(b.minY - top) < 1, abs(b.minX - screen.frame.minX) < 1, abs(b.width - screen.frame.width) < 1, b.height > 1 {
                return b.height
            }
        }
        return nil
    }

    /// A copy of `source`, rendered to this screen's pixel size with a solid strip painted across
    /// the top where the menu bar sits.
    ///
    /// macOS offers no way to colour the menu bar — it draws it itself. But it is translucent
    /// over the desktop picture, so tinting what is behind it is the one lever there is. The
    /// alternative would be Accessibility's "Reduce transparency", which is a system-wide setting
    /// affecting every window, not a cosmetic per-theme one.
    ///
    /// Only the backdrop changes; the menu text and items stay modern.
    /// How a theme's era drew the menu bar, or nil if it should not be painted at all.
    ///
    /// Only the Apple family gets a strip. Every other family either hides the macOS menu bar
    /// outright (the Windows themes do) or draws a bar of its own — the Amiga screen bar, the
    /// BeOS Deskbar, the NeXT menu — so painting an Aqua-grey band across the top of their
    /// wallpaper was noise at best. And a single grey was wrong even for Apple: System 6's bar
    /// was white with a hard black rule, Platinum was flat grey, Aqua was pinstriped.
    struct MenuBarStyle {
        let bottom: NSColor       // at the bar's lower edge
        let top: NSColor          // at the screen's very top
        let rule: NSColor         // the hairline that closes the bar off
        var ruleHeight: CGFloat = 1
        var pinstripe: NSColor?   // Aqua's fine stripes, drawn over the fill

        /// Short, stable fingerprint of the colours, for the rendered strip's filename.
        var cacheTag: String {
            func hex(_ c: NSColor) -> String {
                guard let s = c.usingColorSpace(.sRGB) else { return "x" }
                return String(format: "%02X%02X%02X",
                              Int((s.redComponent * 255).rounded()),
                              Int((s.greenComponent * 255).rounded()),
                              Int((s.blueComponent * 255).rounded()))
            }
            return [hex(bottom), hex(top), hex(rule), String(Int(ruleHeight)),
                    pinstripe.map(hex) ?? "n"].joined(separator: "")
        }
    }

    static func menuBarStyle(for theme: DockThemeConfig) -> MenuBarStyle? {
        guard theme.family?.id == "apple" || theme.id == MacLuna.id || theme.isMacBeOS, theme.hideMenuBarDefault != true else { return nil }
        func c(_ v: CGFloat) -> NSColor { NSColor(srgbRed: v, green: v, blue: v, alpha: 1) }
        if theme.isMacBeOS { return MenuBarStyle(bottom: BeLook.face, top: BeLook.face, rule: BeLook.line) }
        switch theme.name {
        case "Mac OS X · Luna":   // the blue the theme's own bar has in its middle, for when the Mac's shows
            return MenuBarStyle(bottom: MacLuna.rgb(0x1254D2), top: MacLuna.rgb(0x3C8CF8), rule: MacLuna.rgb(0x0B40B0))
        case "Mac OS 6 classic", "System 7.1 (authentic)":
            // System 6 and 7 in 1 bit: plain white, closed off by a hard black rule.
            return MenuBarStyle(bottom: c(1), top: c(1), rule: c(0), ruleHeight: 1)
        case "Mac OS 9.2 Classic":
            // Platinum: flat grey with a white highlight along the top edge.
            return MenuBarStyle(bottom: c(0.867), top: c(0.902), rule: c(0.333))
        case "Mac OS 9 (authentic)":
            // Platinum, flat #DDDDDD.
            return MenuBarStyle(bottom: c(0.867), top: c(0.867), rule: c(0.333))
        case "Rhapsody DR2":
            // DR2, measured off its desktop: flat #DDDDDD closed off by a black rule.
            return MenuBarStyle(bottom: c(0.867), top: c(0.867), rule: c(0))
        case "Mac OS 8 (Copland)":
            // Copland D11E4: flat #DDDDDD, as ClassicMenuBar draws it, so nothing changes when its bar comes in.
            return MenuBarStyle(bottom: c(0.867), top: c(0.867), rule: c(0.333))
        case "Mac OS X":
            // Aqua 10.0 to 10.3: near-white, finely pinstriped.
            return MenuBarStyle(bottom: c(0.937), top: c(0.976), rule: c(0.588),
                                pinstripe: NSColor(srgbRed: 0.898, green: 0.910, blue: 0.937, alpha: 1))
        case "Mac OS X Tiger":
            // 10.4 dropped the pinstripes: white, a faint grey waist, measured off a 10.4 desktop.
            return MenuBarStyle(bottom: c(0.957), top: c(0.996), rule: c(0.784))
        case "Mountain Lion", "Mavericks":   // 10.9 kept 10.8's bar
            return MenuBarStyle(bottom: c(0.894), top: c(0.969), rule: c(0.651))
        default:
            // Snow Leopard and any future Apple theme: the 10.6 bar.
            return MenuBarStyle(bottom: c(0.863), top: c(0.965), rule: c(0.627))
        }
    }

    private func stripe(_ s: MenuBarStyle) -> NSColor? { s.pinstripe }

    private func tintedWallpaperURL(source: URL, for screen: NSScreen, themeName: String,
                                    style: MenuBarStyle) -> URL? {
        let barH = menuBarHeight(of: screen)
        guard barH > 0, let img = NSImage(contentsOf: source) else { return nil }
        let scale = screen.backingScaleFactor
        let pxW = Int(screen.frame.width * scale), pxH = Int(screen.frame.height * scale)
        guard pxW > 0, pxH > 0 else { return nil }
        let stripPx = barH * scale

        let dir = Self.tiledWallpaperDir
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let safe = themeName.replacingOccurrences(of: " ", with: "-")
        // The style goes into the name as well as the theme. Without it a corrected bar colour
        // would never reach the screen: the file for that theme and that wallpaper already
        // exists, so the painted-once strip is served forever.
        let out = dir.appendingPathComponent(
            "\(safe)-\(source.deletingPathExtension().lastPathComponent)-menubar\(Int(barH))-\(style.cacheTag)-\(pxW)x\(pxH).png")
        if FileManager.default.fileExists(atPath: out.path) { Self.markUsed(out); return out }

        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pxW, pixelsHigh: pxH,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                         isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0),
              let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        ctx.imageInterpolation = .high
        img.draw(in: NSRect(x: 0, y: 0, width: CGFloat(pxW), height: CGFloat(pxH)))
        // Unflipped context: the menu bar is at the TOP, i.e. the high-y end.
        let strip = NSRect(x: 0, y: CGFloat(pxH) - stripPx, width: CGFloat(pxW), height: stripPx)
        if style.bottom == style.top {
            style.bottom.setFill()
            strip.fill()
        } else {
            NSGradient(colors: [style.bottom, style.top])?.draw(in: strip, angle: 90)
        }
        if let stripe = stripe(style) {
            stripe.setFill()
            // Aqua's pinstripe: one tinted line every four device pixels, scaled with the display.
            let period = max(2, 4 * scale)
            var y = strip.minY
            while y < strip.maxY {
                NSRect(x: 0, y: y, width: CGFloat(pxW), height: max(1, scale)).fill()
                y += period
            }
        }
        style.rule.setFill()
        NSRect(x: 0, y: strip.minY, width: CGFloat(pxW), height: max(1, style.ruleHeight * scale)).fill()
        NSGraphicsContext.restoreGraphicsState()

        guard let png = rep.representation(using: .png, properties: [:]),
              (try? png.write(to: out)) != nil else { return nil }
        return out
    }

    private func tiledWallpaperURL(tile: URL, for screen: NSScreen, themeName: String) -> URL? {
        guard let tileImg = NSImage(contentsOf: tile) else { return nil }
        let scale = screen.backingScaleFactor
        let pxW = Int(screen.frame.width * scale), pxH = Int(screen.frame.height * scale)
        guard pxW > 0, pxH > 0 else { return nil }
        let dir = Self.tiledWallpaperDir
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let safe = themeName.replacingOccurrences(of: " ", with: "-")
        let out = dir.appendingPathComponent("\(safe)-\(tile.deletingPathExtension().lastPathComponent)-\(pxW)x\(pxH).png")
        if FileManager.default.fileExists(atPath: out.path) { Self.markUsed(out); return out }

        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pxW, pixelsHigh: pxH,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        // Build one pattern cell at device scale (nearest-neighbour keeps the pixels square).
        let cellW = tileImg.size.width * scale, cellH = tileImg.size.height * scale
        let cell = NSImage(size: NSSize(width: cellW, height: cellH))
        cell.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .none
        tileImg.draw(in: NSRect(x: 0, y: 0, width: cellW, height: cellH))
        cell.unlockFocus()

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        NSColor(patternImage: cell).setFill()
        NSRect(x: 0, y: 0, width: pxW, height: pxH).fill()
        NSGraphicsContext.restoreGraphicsState()

        guard let png = rep.representation(using: .png, properties: [:]) else { return nil }
        do { try png.write(to: out) } catch { return nil }
        return out
    }

    /// Where a picture of `image` pixels lies on a screen of `screen` points. Centred, one of its
    /// pixels is a point, as Windows showed it.
    static func wallpaperRect(image: CGSize, screen: CGSize, position: String) -> CGRect {
        var size = image
        switch position {
        case "stretch": size = screen
        case "fit":
            let k = min(screen.width / image.width, screen.height / image.height)
            size = CGSize(width: image.width * k, height: image.height * k)
        default: break
        }
        return CGRect(x: ((screen.width - size.width) / 2).rounded(), y: ((screen.height - size.height) / 2).rounded(), width: size.width, height: size.height)
    }

    /// The strips a fitted picture leaves free on the screen, each in the average colour of the
    /// picture's edge beside it.
    static func fillStrips(around at: NSRect, in r: NSRect, of image: NSImage) {
        let s = image.size, w = s.width / 50, h = s.height / 50
        for (strip, edge) in [
            (NSRect(x: r.minX, y: at.maxY, width: r.width, height: r.maxY - at.maxY), NSRect(x: 0, y: s.height - h, width: s.width, height: h)),
            (NSRect(x: r.minX, y: r.minY, width: r.width, height: at.minY - r.minY), NSRect(x: 0, y: 0, width: s.width, height: h)),
            (NSRect(x: r.minX, y: r.minY, width: at.minX - r.minX, height: r.height), NSRect(x: 0, y: 0, width: w, height: s.height)),
            (NSRect(x: at.maxX, y: r.minY, width: r.maxX - at.maxX, height: r.height), NSRect(x: s.width - w, y: 0, width: w, height: s.height)),
        ] where strip.width > 0 && strip.height > 0 {
            guard let dot = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1, pixelsHigh: 1, bitsPerSample: 8, samplesPerPixel: 4,
                                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                  let ctx = NSGraphicsContext(bitmapImageRep: dot) else { continue }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = ctx
            ctx.imageInterpolation = .high
            image.draw(in: NSRect(x: 0, y: 0, width: 1, height: 1), from: edge, operation: .copy, fraction: 1)
            NSGraphicsContext.restoreGraphicsState()
            dot.colorAt(x: 0, y: 0)?.setFill()
            strip.insetBy(dx: -1, dy: -1).fill()   // reaches under the picture, so no hairline stays between
        }
    }

    /// The wallpaper fitted, stretched, or centred on Windows' teal, drawn at the screen's size
    /// (setDesktopImageURL's own scaling leaves the ground to the last picture's setting).
    private func positionedWallpaperURL(_ source: URL, for screen: NSScreen, position: String, themeName: String) -> URL? {
        guard let image = NSImage(contentsOf: source), let first = image.representations.first, first.pixelsWide > 0 else { return nil }
        let scale = screen.backingScaleFactor, size = screen.frame.size
        let pxW = Int(size.width * scale), pxH = Int(size.height * scale)
        let dir = Self.tiledWallpaperDir
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let stamp = Int((try? source.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970 ?? 0)
        let out = dir.appendingPathComponent("\(themeName.replacingOccurrences(of: " ", with: "-"))-\(source.deletingPathExtension().lastPathComponent)-\(stamp)-\(position == "fit" ? "fitted" : position)-\(pxW)x\(pxH).png")
        if FileManager.default.fileExists(atPath: out.path) { Self.markUsed(out); return out }
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pxW, pixelsHigh: pxH, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        NSColor(deviceRed: 0, green: 128 / 255, blue: 128 / 255, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: pxW, height: pxH).fill()
        ctx.imageInterpolation = position == "center" ? .none : .high
        let r = Self.wallpaperRect(image: CGSize(width: first.pixelsWide, height: first.pixelsHigh), screen: size, position: position)
        let at = NSRect(x: r.minX * scale, y: r.minY * scale, width: r.width * scale, height: r.height * scale)
        if position == "fit" { Self.fillStrips(around: at, in: NSRect(x: 0, y: 0, width: pxW, height: pxH), of: image) }
        image.draw(in: at)
        NSGraphicsContext.restoreGraphicsState()
        guard let png = rep.representation(using: .png, properties: [:]), (try? png.write(to: out)) != nil else { return nil }
        return out
    }

    func restoreWallpapers() {
        AppearanceAdapter.restore()   // matched appearance/accent returns with the wallpaper
        CursorThemeManager.shared.restore()   // and so does the user's cursor
        TerminalThemer.restore()      // and so does the user's Terminal profile
        SystemTweaksAdapter.restore() // and the real Finder/system look reverts too
        NotchHider.restore()          // and the display its own resolution
        SecondaryMenuBarCover.shared.hide()
        guard !savedWallpapers.isEmpty || anyScreenShowsOwnWallpaper() else { return }
        applyOriginalWallpapers()
        print("[Theme] Wallpaper restore pass complete — \(pendingWallpaperSpaces) other Space(s) get theirs back when next shown")
    }

    /// Launch recovery for the WALLPAPER ONLY. A previous session set a theme wallpaper but was
    /// killed (crash / Mac restart) before restoring it, so the OS still shows the theme wallpaper
    /// while RetroMac starts clean — every other themed change resets via its own restoreIfNeeded,
    /// but the wallpaper had none, so it stuck until the user toggled a theme on+off. `savedWallpapers`
    /// is loaded from the persisted backup in init, so this puts the user's original back at launch.
    func restoreWallpapersIfNeeded() {
        // An EMPTY backup used to mean "nothing to do" — which is exactly how a screen stayed
        // stuck on a theme wallpaper forever once its backup was lost. If any screen still shows
        // one of ours, run the pass anyway so `applyOriginalWallpapers` can rescue it.
        guard !savedWallpapers.isEmpty || anyScreenShowsOwnWallpaper() else { return }
        applyOriginalWallpapers()
        print("[Theme] Launch wallpaper recovery complete")
    }

    /// The theme is off and a Space was just switched to: if it still shows our picture, the
    /// user's goes back. Nothing to do (no IPC either) for a Space without a backup.
    private func restorePendingSpaces(displaySettling: Bool = false) {
        // With a display just connected, macOS may show a Space of the built-in one that it keeps for
        // that arrangement, dressed long ago and without a backup: that one gets macOS's picture.
        guard NSScreen.screens.contains(where: { savedWallpapers[wallpaperKey(for: $0)] != nil })
                || displaySettling && anyScreenShowsOwnWallpaper() else { return }
        applyOriginalWallpapers(onlyIfOurs: true, displaySettling: displaySettling)
    }

    /// Spaces that still show a theme picture and get the user's back when they are next shown.
    var pendingWallpaperSpaces: Int { WallpaperSpaces.pendingSpaces(in: savedWallpapers) }

    /// The main screen's picture as the user had it, for the preview of "Keep my wallpaper".
    func usersWallpaper() -> URL? {
        guard let screen = NSScreen.main else { return nil }
        if let saved = savedWallpapers[wallpaperKey(for: screen)] { return saved }
        return NSWorkspace.shared.desktopImageURL(for: screen).flatMap { isOwnWallpaper($0) ? nil : $0 }
    }

    /// True if any connected screen currently displays a RetroMac theme wallpaper.
    func anyScreenShowsOwnWallpaper() -> Bool {
        NSScreen.screens.contains { screen in
            guard let current = NSWorkspace.shared.desktopImageURL(for: screen) else { return false }
            return isOwnWallpaper(current)
        }
    }

    /// Puts the user's picture back on the Space each screen shows now and forgets that Space's
    /// backup. Other Spaces keep theirs until they are shown (`restorePendingSpaces`): macOS only
    /// sets the picture of the Space on screen.
    /// `onlyIfOurs`: only screens with a backup for this Space, and leave one alone that no longer
    /// shows one of our pictures (the user picked another).
    /// `displaySettling`: a display just connected may not name its picture yet, so "not ours" does
    /// not end its backup; the next change of Space decides.
    private func applyOriginalWallpapers(onlyIfOurs: Bool = false, displaySettling: Bool = false) {
        let ws = NSWorkspace.shared
        for screen in NSScreen.screens where !showsFullscreenSpace(screen) {
            let key = wallpaperKey(for: screen)
            if onlyIfOurs, !displaySettling, savedWallpapers[key] == nil { continue }
            if displaySettling, !(ws.desktopImageURL(for: screen).map(isOwnWallpaper) ?? false) { continue }
            defer {
                savedWallpapers.removeValue(forKey: key)
                savedWallpapers.removeValue(forKey: screenKey(for: screen))   // an older build's one per screen
            }
            let current = (onlyIfOurs || WallpaperSpaces.original(for: key, in: savedWallpapers) == nil)
                ? ws.desktopImageURL(for: screen) : nil
            if onlyIfOurs, !(current.map(isOwnWallpaper) ?? false) { continue }
            // Prefer the captured original. If there is none (a screen connected only after the
            // theme was applied, or a backup lost with an older build), the screen must still not
            // be left showing OUR wallpaper — fall back to the system default in that case.
            var target = WallpaperSpaces.original(for: key, in: savedWallpapers)
            // Unless another RetroMac runs, the dev build beside the release: the picture may be the
            // theme it has on.
            if target == nil, let current, isOwnWallpaper(current), let given = givenBack[key] {
                target = given
            } else if target == nil, let current, isOwnWallpaper(current), !SystemTweaksAdapter.anotherRetroMacRuns {
                target = Self.systemDefaultWallpaper
                print("[Theme] No backup for \(key) (\(screen.localizedName)) but it still shows a theme wallpaper — falling back to the system default")
            }
            guard let original = target else {
                print("[Theme] No saved wallpaper for \(key) (\(screen.localizedName)) — leaving as-is")
                continue
            }
            let ok = FileManager.default.fileExists(atPath: original.path)
            do {
                try ws.setDesktopImageURL(original, for: screen, options: [:])
                givenBack[key] = original
                print("[Theme] Restored \(key) (\(screen.localizedName)) → \(original.lastPathComponent)\(ok ? "" : " [WARNING: file missing]")")
            } catch {
                print("[Theme] FAILED to restore \(key) (\(screen.localizedName)) → \(original.path): \(error.localizedDescription)")
            }
        }
        lastSetWallpaper.removeAll()
        persistWallpaperBackup()
    }

    private func persistWallpaperBackup() {
        if savedWallpapers.isEmpty {
            defaults.removeObject(forKey: wallpaperBackupKey)
        } else {
            let dict = savedWallpapers.mapValues { $0.absoluteString }
            defaults.set(dict, forKey: wallpaperBackupKey)
        }
        defaults.synchronize()   // flush so a crash/restart can still restore the user's wallpaper
    }

    /// A `data:` URL for one of the active theme's `icons/` files, so a sandboxed widget WebView
    /// (which only has read access to its own `Widgets/` folder) can show a theme icon in its
    /// title bar. Returns nil when the icon is missing.
    func iconDataURL(_ name: String?) -> String? {
        guard let url = activeTheme?.iconResource(name),
              let data = try? Data(contentsOf: url) else { return nil }
        let ext = url.pathExtension.lowercased()
        let mime = (ext == "jpg" || ext == "jpeg") ? "image/jpeg" : (ext == "gif" ? "image/gif" : "image/png")
        return "data:\(mime);base64,\(data.base64EncodedString())"
    }

    func icon(for bundleID: String, size: CGFloat) -> NSImage {
        // The delivered package's revision is part of the key: a new package is never shown
        // from an old cache entry (ICO-11).
        let pack = activeTheme.map { IconPackStore.shared.revision(themeID: $0.stableID) } ?? "-"
        let day = bundleID == CalendarDockIcon.bundleID ? "_" + CalendarDockIcon.dayKey() + (calendarDated ? "_d" : "") : ""
        let cacheKey = "\(activeTheme?.name ?? "default")_\(bundleID)_\(Int(size))_\(pack)\(day)" as NSString
        if let cached = iconCache.object(forKey: cacheKey) {
            return cached
        }

        let image = loadIcon(for: bundleID, size: size)
        iconCache.setObject(image, forKey: cacheKey)
        return image
    }

    /// Whether the app wears an icon of the theme's own: the user's choice, the delivered package
    /// or the theme's mapping. Surfaces that show only themed art ask this, so a package counts
    /// everywhere a mapping does (ICO-09).
    func hasThemedIcon(for bundleID: String) -> Bool {
        guard let theme = activeTheme else { return false }
        return iconOverrides[theme.stableID]?[bundleID] != nil
            || IconPackStore.shared.entry(themeID: theme.stableID, bundleID: bundleID).map { $0.usageStatus != .notForRelease } == true
            || theme.iconURL(for: bundleID) != nil
    }

    /// For the classic Mac surfaces (Apple menu, application menu, Platinum title bars), which show
    /// the theme's icon for an app or its generic one, never the real macOS icon.
    func classicAppIcon(for bundleID: String?, size: CGFloat = 32) -> NSImage? {
        if let bundleID, hasThemedIcon(for: bundleID) { return icon(for: bundleID, size: size) }
        return activeTheme?.classicAppIcon(for: nil)
    }

    /// ICO-07, the one order every surface uses: the user's own choice for this theme, the
    /// delivered icon package, the theme's own mapping, the app's native icon, a generic one.
    private func loadIcon(for bundleID: String, size: CGFloat) -> NSImage {
        if let themeName = activeTheme?.stableID,
           let customPath = iconOverrides[themeName]?[bundleID] {
            if let img = NSImage(contentsOfFile: customPath) {
                img.size = NSSize(width: size, height: size)
                return img
            }
        }

        if bundleID == CalendarDockIcon.bundleID, calendarDated, let theme = activeTheme,
           let blank = NSImage(contentsOf: theme.iconsDirectory.appendingPathComponent(CalendarDockIcon.blankFile)) {
            return CalendarDockIcon.render(blank: blank, size: size)
        }

        if let theme = activeTheme, let img = IconPackStore.shared.image(themeID: theme.stableID, bundleID: bundleID, size: size) {
            return theme.config.hasMac256Palette ? Mac256.icon(img, points: size) : img
        }

        if let theme = activeTheme, let iconURL = theme.iconURL(for: bundleID) {
            if let img = XPAqua.icon(contentsOf: iconURL, points: size) {
                img.size = NSSize(width: size, height: size)
                // Mapped/custom artwork is shown crisp (hi-res) — only un-mapped system
                // apps get auto-pixelated (below) so they blend into a pixel theme. A
                // 256-colour theme snaps even its own artwork, so nothing is outside the table.
                return theme.config.hasMac256Palette ? Mac256.icon(img, points: size) : img
            }
        }

        // Only use fallback if the theme intended to have an icon for this app
        // (mapping exists but file is missing). If no mapping exists, fall through to system icon.
        if let theme = activeTheme,
           theme.config.iconMappings[bundleID] != nil,
           let fallbackURL = theme.fallbackIconURL() {
            if let img = NSImage(contentsOf: fallbackURL) {
                img.size = NSSize(width: size, height: size)
                return img
            }
        }

        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            var icon = NSWorkspace.shared.icon(forFile: url.path)
            icon.size = NSSize(width: size, height: size)
            // Pixel themes: auto-pixelate un-mapped apps' real icons so the whole dock
            // reads as one consistent pixel-art set without needing per-app artwork.
            if activeTheme?.config.isPixelated == true {
                icon = pixelated(icon, to: size)
            }
            // B/W themes (e.g. Mac OS 6): desaturate un-mapped system icons so every
            // running app blends into the monochrome look.
            if activeTheme?.config.icon.monochrome == true {
                icon = grayscaled(icon, size: size)
            }
            // A 256-colour theme: the icon snapped to the Mac's standard colour table.
            if activeTheme?.config.hasMac256Palette == true { icon = Mac256.icon(icon, points: size) }
            return icon
        }

        let fallback = NSImage(systemSymbolName: "app.fill", accessibilityDescription: nil)
            ?? NSImage(size: NSSize(width: size, height: size))
        fallback.size = NSSize(width: size, height: size)
        return fallback
    }

    /// Pixelate `image` only when the active theme is pixelated. For icons loaded
    /// outside `loadIcon` (e.g. the trash icon) so they match the rest of the dock.
    func pixelatedIfNeeded(_ image: NSImage, size: CGFloat) -> NSImage {
        var img = image
        if activeTheme?.config.isPixelated == true { img = pixelated(img, to: size) }
        if activeTheme?.config.icon.monochrome == true { img = grayscaled(img, size: size) }
        if activeTheme?.config.hasMac256Palette == true { img = Mac256.icon(img, points: size) }
        return img
    }

    /// Desaturate an icon to grayscale (B/W themes like Mac OS 6). Pure AppKit draw at the
    /// TARGET size with a saturation blend — the earlier CoreImage version ran the filter
    /// over the icon's largest rep (often 1024px TIFF) per app and beachballed the
    /// Applications widget.
    private func grayscaled(_ image: NSImage, size: CGFloat) -> NSImage {
        let px = Int(size * 2)   // retina
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return image }
        rep.size = NSSize(width: size, height: size)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let r = NSRect(x: 0, y: 0, width: size, height: size)
        image.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1.0)
        NSColor(calibratedWhite: 0.5, alpha: 1).setFill()
        r.fill(using: .saturation)                                            // drop the chroma
        image.draw(in: r, from: .zero, operation: .destinationIn, fraction: 1.0)   // restore alpha
        NSGraphicsContext.restoreGraphicsState()
        let out = NSImage(size: NSSize(width: size, height: size))
        out.addRepresentation(rep)
        return out
    }

    /// Downsample an icon to a small grid, then nearest-neighbour upscale → chunky
    /// pixel-art look. Used for un-mapped apps in pixelated themes.
    private func pixelated(_ image: NSImage, to size: CGFloat) -> NSImage {
        let blocks = 24
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: blocks, pixelsHigh: blocks,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
            image.size = NSSize(width: size, height: size)
            return image
        }
        rep.size = NSSize(width: blocks, height: blocks)
        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = ctx
            ctx.imageInterpolation = .high   // smooth downscale into the grid
            image.draw(in: NSRect(x: 0, y: 0, width: blocks, height: blocks),
                       from: .zero, operation: .copy, fraction: 1.0)
        }
        NSGraphicsContext.restoreGraphicsState()

        let out = NSImage(size: NSSize(width: size, height: size))
        out.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .none   // nearest upscale → blocky
        // Inset slightly so the pixelated (edge-to-edge) system icons match the visual
        // size of the padded custom artwork instead of looking a touch larger.
        let inset = size * 0.08
        rep.draw(in: NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2),
                 from: NSRect(x: 0, y: 0, width: blocks, height: blocks),
                 operation: .copy, fraction: 1.0, respectFlipped: true,
                 hints: [.interpolation: NSImageInterpolation.none])
        out.unlockFocus()
        return out
    }

    /// Returns the real system icon for a bundle ID (no theme icons, no fallback).
    /// Only custom user overrides are applied.
    func systemIcon(for bundleID: String, size: CGFloat) -> NSImage {
        // Check custom override first (user explicitly set this)
        if let themeName = activeTheme?.stableID,
           let customPath = iconOverrides[themeName]?[bundleID] {
            if let img = NSImage(contentsOfFile: customPath) {
                img.size = NSSize(width: size, height: size)
                return img
            }
        }

        // Use the real app icon from the system
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            icon.size = NSSize(width: size, height: size)
            return icon
        }

        let fallback = NSImage(systemSymbolName: "app.fill", accessibilityDescription: nil)
            ?? NSImage(size: NSSize(width: size, height: size))
        fallback.size = NSSize(width: size, height: size)
        return fallback
    }

    func clearCache() {
        iconCache.removeAllObjects()
    }

    // MARK: - Per-Theme Icon Overrides

    /// `theme` may be a stable id or a display name; both resolve to the id used for storage.
    func customIconPath(for bundleID: String, theme: String? = nil) -> String? {
        let name = theme.flatMap { self.theme(for: $0)?.stableID ?? $0 } ?? activeTheme?.stableID ?? ""
        return iconOverrides[name]?[bundleID]
    }

    func customIcons(themeID: String) -> [String: String] { iconOverrides[themeID] ?? [:] }

    /// `themeID`: the theme that gets it; nil for the one that is on.
    func setCustomIcon(for bundleID: String, path: String?, themeID: String? = nil) {
        guard let themeName = themeID ?? activeTheme?.stableID else { return }
        if iconOverrides[themeName] == nil {
            iconOverrides[themeName] = [:]
        }
        iconOverrides[themeName]?[bundleID] = path
        defaults.set(iconOverrides, forKey: overridesKey)
        iconCache.removeAllObjects()
        NotificationCenter.default.post(name: .dockAppsChanged, object: nil)
    }

    func hasOverrides(for theme: String? = nil) -> Bool {
        let name = theme.flatMap { self.theme(for: $0)?.stableID ?? $0 } ?? activeTheme?.stableID ?? ""
        guard let overrides = iconOverrides[name] else { return false }
        return !overrides.isEmpty
    }

    func saveExistingTheme() throws {
        guard let theme = activeTheme, !theme.isBuiltIn else {
            print("[Theme] Cannot save: no active user theme")
            return
        }
        guard let overrides = iconOverrides[theme.stableID], !overrides.isEmpty else {
            print("[Theme] No overrides to save for \(theme.name)")
            return
        }

        let fm = FileManager.default
        let iconsDir = theme.iconsDirectory
        try? fm.createDirectory(at: iconsDir, withIntermediateDirectories: true)

        // Audit 68 P2-04: the pictures of this save go in under names of their own (a generation)
        // and replace nothing; the config written in one atomic step switches to all of them at
        // once. A failure before that leaves the old pictures and config as they were.
        var updatedConfig = theme.config
        let generation = "-" + UUID().uuidString.prefix(8).lowercased()
        var written: [URL] = []
        var switched = false
        defer { if !switched { for u in written { try? fm.removeItem(at: u) } } }
        for (bundleID, sourcePath) in overrides {
            let iconName = Self.iconFileName(bundleID, ext: (sourcePath as NSString).pathExtension, suffix: generation)
            let dest = iconsDir.appendingPathComponent(iconName)
            try fm.copyItem(atPath: sourcePath, toPath: dest.path)   // never writes over
            written.append(dest)
            updatedConfig.iconMappings[bundleID] = iconName
        }

        try theme.save(config: updatedConfig)
        switched = true
        // The pictures nothing points at any more, plain files of the icons folder only.
        let kept = Set(updatedConfig.iconMappings.values)
        for old in Set(theme.config.iconMappings.values) where !kept.contains(old) && !old.contains("/") {
            try? fm.removeItem(at: iconsDir.appendingPathComponent(old))
        }
        iconOverrides.removeValue(forKey: theme.stableID)
        defaults.set(iconOverrides, forKey: overridesKey)
        iconCache.removeAllObjects()
        reload()
        print("[Theme] Saved overrides to existing theme: \(theme.name)")
    }

    /// A bundle ID as the file name of its picture, one to one: "." becomes "_" as it always did,
    /// and a real "_", "%" or "/" is escaped, so "a.b" and "a_b" never share a file (Audit 68 P2-04).
    static func iconFileName(_ bundleID: String, ext: String, suffix: String = "") -> String {
        let escaped = bundleID.replacingOccurrences(of: "%", with: "%25").replacingOccurrences(of: "_", with: "%5F")
            .replacingOccurrences(of: "/", with: "%2F").replacingOccurrences(of: ".", with: "_")
        return escaped + suffix + "." + (ext.isEmpty ? "png" : ext)
    }

    var canSaveExistingTheme: Bool {
        guard let theme = activeTheme, !theme.isBuiltIn else { return false }
        return hasOverrides(for: theme.name)
    }

    func saveAsNewTheme(name: String) throws {
        guard let base = activeTheme else { return }
        let safeName = name.replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        let fm = FileManager.default
        try fm.createDirectory(at: userThemesDir, withIntermediateDirectories: true)

        // Built in a staging folder beside the themes and moved in only when complete, under a
        // name no bundle uses yet. Saving under a taken name used to delete that bundle first —
        // the source itself when the active user theme was saved again under its own name.
        let staging = userThemesDir.appendingPathComponent(".staging-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }
        let destURL = staging.appendingPathComponent("\(safeName).retromactheme")
        try fm.copyItem(at: base.url, to: destURL)

        var newConfig = base.config
        newConfig.name = name

        let iconsDir = destURL.appendingPathComponent("icons")
        try? fm.createDirectory(at: iconsDir, withIntermediateDirectories: true)

        if let overrides = iconOverrides[base.stableID] {
            for (bundleID, sourcePath) in overrides {
                let iconName = Self.iconFileName(bundleID, ext: (sourcePath as NSString).pathExtension)
                let destPath = iconsDir.appendingPathComponent(iconName)
                try? fm.removeItem(at: destPath)
                try fm.copyItem(atPath: sourcePath, toPath: destPath.path)
                newConfig.iconMappings[bundleID] = iconName
            }
        }

        // "Save as new theme" produces a genuinely NEW theme, so it must not keep the source's
        // id — otherwise the copy and the original would share every per-theme setting, and
        // selecting one would select the other. Written before reload() so the bundle re-read
        // from disk picks the new identity up.
        let newID = "user.\(ThemeBundle.slugify(name)).\(UUID().uuidString.prefix(8).lowercased())"
        newConfig.id = newID
        newConfig.schemaVersion = max(newConfig.schemaVersion ?? 0, 2)

        let newBundle = try ThemeBundle(url: destURL, isBuiltIn: false)
        try newBundle.save(config: newConfig)
        try fm.moveItem(at: destURL, to: Self.freeURL(for: safeName, in: userThemesDir))

        iconOverrides.removeValue(forKey: base.stableID)
        defaults.set(iconOverrides, forKey: overridesKey)

        reload()
        AppSettings.shared.dockTheme = newID
        print("[Theme] Saved new theme: \(name) [\(newID)]")
    }

    /// A theme bundle URL in `dir` that nothing uses yet: "Name", then "Name 2", "Name 3" … as the
    /// Finder numbers copies. `fileExists` follows the volume's case rule, so "cool" finds "Cool".
    static func freeURL(for stem: String, in dir: URL) -> URL {
        var url = dir.appendingPathComponent("\(stem).retromactheme"), n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = dir.appendingPathComponent("\(stem) \(n).retromactheme"); n += 1
        }
        return url
    }

    /// Returns the imported theme's id (what `dockTheme` holds), so a caller can select it.
    /// `expectedID` (the catalogue's) is checked before anything is installed. A .zip is unpacked
    /// here too; callers on the main thread unpack first with `unpack` off it.
    @discardableResult
    func importTheme(from sourceURL: URL, expectedID: String? = nil) throws -> String? {
        if sourceURL.pathExtension.lowercased() == "zip" {
            let (bundle, tmp) = try Self.unpack(sourceURL)
            defer { try? FileManager.default.removeItem(at: tmp) }
            return try importTheme(from: bundle, expectedID: expectedID)
        }
        try FileManager.default.createDirectory(at: userThemesDir, withIntermediateDirectories: true)
        let id = try installThemeBundle(sourceURL, expectedID: expectedID)
        reload()
        print("[Theme] Imported theme from \(sourceURL.lastPathComponent)")
        return id
    }

    /// A theme .zip unpacked into a temporary folder (the caller removes `tmp`): touches nothing
    /// of the manager's, so it runs on any thread; a long boot film no longer stalls the menus.
    static func unpack(_ zip: URL) throws -> (bundle: URL, tmp: URL) {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("rmtheme-import-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        do {
            let unzip = Process()
            unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            unzip.arguments = ["-x", "-k", zip.path, tmp.path]
            unzip.standardOutput = FileHandle.nullDevice
            unzip.standardError = FileHandle.nullDevice
            try unzip.run(); unzip.waitUntilExit()
            guard unzip.terminationStatus == 0 else {
                throw NSError(domain: "RetroMac", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not unzip the theme archive."])
            }
            guard let bundle = findThemeBundle(in: tmp) else {
                throw NSError(domain: "RetroMac", code: 2, userInfo: [NSLocalizedDescriptionKey: "No .retromactheme bundle found inside the .zip."])
            }
            return (bundle, tmp)
        } catch {
            try? fm.removeItem(at: tmp)
            throw error
        }
    }

    /// Put a user theme in the Trash (recoverable). Built-in themes cannot be deleted. When it is
    /// the selected theme, the selection moves to Maik's Favourite (or the first built-in) first,
    /// so nothing is left pointing at a theme that is gone.
    func deleteTheme(stableID: String) throws {
        guard let theme = availableThemes.first(where: { $0.stableID == stableID }), !theme.isBuiltIn else { return }
        if ThemeManager.resolve(AppSettings.shared.dockTheme, in: availableThemes)?.stableID == stableID,
           let fallback = availableThemes.first(where: { $0.stableID == "com.retromac.personal.maiks-favourite" })
                ?? availableThemes.first(where: \.isBuiltIn) {
            AppSettings.shared.dockTheme = fallback.stableID
        }
        try FileManager.default.trashItem(at: theme.url, resultingItemURL: nil)
        reload()
        print("[Theme] Moved \(theme.name) to the Trash")
    }

    @discardableResult
    private func installThemeBundle(_ src: URL, expectedID: String? = nil) throws -> String? {
        // Replace the bundle that carries the same theme id, not merely the same file name:
        // a renamed .retromactheme must still update the theme it *is*, and an unrelated theme
        // that happens to share a file name must not be clobbered.
        // Not a theme, not installed: a folder that merely has the extension would otherwise be
        // copied in and sit in the list as a broken entry.
        let incomingID: String
        do { incomingID = try ThemeBundle(url: src).stableID }
        catch { throw NSError(domain: "RetroMac", code: 3, userInfo: [NSLocalizedDescriptionKey: "This is not a valid RetroMac theme (\(error.localizedDescription))."]) }
        if let expectedID, incomingID != expectedID {
            throw NSError(domain: "RetroMac", code: 4, userInfo: [NSLocalizedDescriptionKey: "The download is not the theme the catalogue named, so it was not installed."])
        }
        let existing = availableThemes.first { !$0.isBuiltIn && $0.stableID == incomingID }
        try Self.install(bundleAt: src, into: userThemesDir, replacing: existing?.url)
        return incomingID
    }

    /// Copy-then-swap install. Staging lives inside `themesDir` so it is on the same volume and
    /// `replaceItemAt` can do an atomic exchange: a copy that fails half-way (bad archive, full
    /// disk, denied permission) leaves the previously installed theme completely untouched.
    static func install(bundleAt src: URL, into themesDir: URL, replacing existing: URL?) throws {
        let fm = FileManager.default
        // No theme with this id: a free name, never the bundle of another theme that shares it.
        let destURL = existing ?? freeURL(for: src.deletingPathExtension().lastPathComponent, in: themesDir)

        let staging = themesDir.appendingPathComponent(".staging-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }

        let staged = staging.appendingPathComponent(destURL.lastPathComponent)
        try fm.copyItem(at: src, to: staged)

        if fm.fileExists(atPath: destURL.path) {
            _ = try fm.replaceItemAt(destURL, withItemAt: staged)
        } else {
            try fm.moveItem(at: staged, to: destURL)
        }
    }

    /// Locate a *.retromactheme bundle at the archive root or one level deep (skips __MACOSX).
    private static func findThemeBundle(in dir: URL) -> URL? {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey]) else { return nil }
        if let direct = items.first(where: { $0.pathExtension == "retromactheme" }) { return direct }
        for sub in items where sub.lastPathComponent != "__MACOSX"
            && ((try? sub.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true) {
            if let nested = (try? fm.contentsOfDirectory(at: sub, includingPropertiesForKeys: nil))?
                .first(where: { $0.pathExtension == "retromactheme" }) { return nested }
        }
        return nil
    }

    // MARK: - Apply Theme Icons to System

    /// Apply the current theme's icons to actual apps on disk via NSWorkspace.setIcon
    func applyIconsToSystem() {
        guard let theme = activeTheme else { return }
        let apps = AppManager.shared.apps
        var applied = 0

        for app in apps {
            let bid = app.bundleID
            guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) else { continue }

            // Load the icon this theme would display
            let img = loadIcon(for: bid, size: 512)

            // Check if we have a themed icon (not just the system icon)
            let hasThemeIcon = iconOverrides[theme.stableID]?[bid] != nil
                || theme.iconURL(for: bid) != nil

            if hasThemeIcon {
                if NSWorkspace.shared.setIcon(img, forFile: appURL.path, options: []) {
                    applied += 1
                }
            }
        }
        print("[Theme] Applied \(applied) icons to system apps")
    }

    /// Revert all system app icons to their originals
    func revertSystemIcons() {
        let apps = AppManager.shared.apps
        var reverted = 0

        for app in apps {
            guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID) else { continue }
            if NSWorkspace.shared.setIcon(nil, forFile: appURL.path, options: []) {
                reverted += 1
            }
        }
        print("[Theme] Reverted \(reverted) system app icons")
    }
}

/// The wallpaper backup per screen and Space, as plain functions of its keys.
///
/// A key is `<screen uuid>|<Space uuid>`. A key without a Space is the one-per-screen backup an
/// older build kept (or one taken while the window server named no Space); it stands in for any
/// Space of that screen that has none of its own.
enum WallpaperSpaces {
    /// A picture inside a theme built into any app: the dev build's beside the release, or a
    /// RetroMac that has since been moved, as much as this one's.
    static func isThemeFile(_ url: URL) -> Bool {
        let dirs = url.standardizedFileURL.pathComponents.dropLast()
        guard let app = dirs.firstIndex(where: { $0.hasSuffix(".app") }) else { return false }
        return dirs[app...].contains { $0.hasSuffix(".retromactheme") }
    }

    static func key(screen: String, space: String?) -> String {
        space.map { "\(screen)|\($0)" } ?? screen
    }

    static func original(for key: String, in saved: [String: URL]) -> URL? {
        saved[key] ?? key.split(separator: "|", maxSplits: 1).first.flatMap { saved[String($0)] }
    }

    /// Without the backups of Spaces that are gone: nobody can show them again.
    static func pruned(_ saved: [String: URL], liveSpaces: Set<String>) -> [String: URL] {
        saved.filter { key, _ in
            guard let bar = key.firstIndex(of: "|") else { return true }
            return liveSpaces.contains(String(key[key.index(after: bar)...]))
        }
    }

    static func pendingSpaces(in saved: [String: URL]) -> Int {
        saved.keys.filter { $0.contains("|") }.count
    }
}

/// macOS's own record of every Space's desktop picture (com.apple.wallpaper/Store/Index.plist),
/// read only, never written: Spaces ▸ Space uuid ("" for the first) ▸ Displays ▸ display uuid ▸
/// Desktop ▸ Content ▸ Choices, an image choice carrying its file as a small property list.
enum WallpaperStore {
    static var url: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/com.apple.wallpaper/Store/Index.plist")
    }

    static func originals(isOwn: (URL) -> Bool) -> [String: URL] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        return originals(from: data, isOwn: isOwn)
    }

    /// `<display uuid>|<Space uuid>` → the picture file, for image choices only (a dynamic or
    /// colour wallpaper has no file to set back) and none of ours.
    static func originals(from data: Data, isOwn: (URL) -> Bool) -> [String: URL] {
        guard let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let spaces = root["Spaces"] as? [String: Any] else { return [:] }
        var out: [String: URL] = [:]
        for (space, value) in spaces {
            guard let displays = (value as? [String: Any])?["Displays"] as? [String: Any] else { continue }
            for (display, entry) in displays {
                guard let choices = (((entry as? [String: Any])?["Desktop"] as? [String: Any])?["Content"] as? [String: Any])?["Choices"] as? [[String: Any]],
                      let config = choices.first(where: { ($0["Provider"] as? String) == "com.apple.wallpaper.choice.image" })?["Configuration"] as? Data,
                      let plist = try? PropertyListSerialization.propertyList(from: config, format: nil) as? [String: Any],
                      let relative = (plist["url"] as? [String: Any])?["relative"] as? String,
                      let file = URL(string: relative), file.isFileURL, !isOwn(file) else { continue }
                out[WallpaperSpaces.key(screen: display, space: space)] = file
            }
        }
        return out
    }
}
