import AppKit
import Combine

// "Complete the look": what the page may change, held apart from the settings until Apply.

/// One value of a draft: how to tell two records apart in it, and how to carry it over.
struct LookField<Root> {
    let id: String
    let same: (Root, Root) -> Bool
    let copy: (inout Root, Root) -> Void
    /// Puts `now` into a draft made from `base`; true when both had changed it, each its own way.
    let merge: (_ draft: inout Root, _ base: Root, _ now: Root) -> Bool

    init<V: Equatable>(_ id: String, _ path: WritableKeyPath<Root, V>) {
        self.id = id
        same = { $0[keyPath: path] == $1[keyPath: path] }
        copy = { $0[keyPath: path] = $1[keyPath: path] }
        merge = { draft, base, now in
            let mine = draft[keyPath: path] != base[keyPath: path] && draft[keyPath: path] != now[keyPath: path]
            draft[keyPath: path] = now[keyPath: path]
            return mine
        }
    }

    /// A selection: every element is a choice of its own, so two changes never collide.
    init<E>(selection id: String, _ path: WritableKeyPath<Root, Set<E>>) {
        self.id = id
        same = { $0[keyPath: path] == $1[keyPath: path] }
        copy = { $0[keyPath: path] = $1[keyPath: path] }
        merge = { draft, base, now in
            let touched = draft[keyPath: path].symmetricDifference(base[keyPath: path])
            draft[keyPath: path] = now[keyPath: path].subtracting(touched).union(touched.intersection(draft[keyPath: path]))
            return false
        }
    }

    /// A list whose order counts: what came or went outside comes and goes here, the rest stays as arranged.
    init<E: Hashable>(list id: String, _ path: WritableKeyPath<Root, [E]>) {
        self.id = id
        same = { $0[keyPath: path] == $1[keyPath: path] }
        copy = { $0[keyPath: path] = $1[keyPath: path] }
        merge = { draft, base, now in
            let mine = draft[keyPath: path], was = base[keyPath: path], new = now[keyPath: path]
            guard mine != was else { draft[keyPath: path] = new; return false }
            let gone = Set(was).subtracting(new)
            draft[keyPath: path] = mine.filter { !gone.contains($0) } + new.filter { !was.contains($0) && !mine.contains($0) }
            return false
        }
    }
}

/// A setting that stands for itself: kept in the draft as it is, written as it is.
struct LookOption {
    /// What has to happen once it is written, where the theme it belongs to is on.
    enum After { case none, reapply, wallpaper, widgets, strip, dockOnly, appearance, cursor, terminal, tweaks, notch }
    let id: String
    let path: PartialKeyPath<AppSettings>
    let after: After
    let read: (AppSettings) -> AnyHashable
    let write: (AppSettings, AnyHashable) -> Void

    init<V: Hashable>(_ id: String, _ path: ReferenceWritableKeyPath<AppSettings, V>, _ after: After = .none) {
        (self.id, self.path, self.after) = (id, path, after)
        read = { AnyHashable($0[keyPath: path]) }
        write = { if let v = $1.base as? V, $0[keyPath: path] != v { $0[keyPath: path] = v } }
    }

    static let all: [LookOption] = [
        // Desktop
        .init("themeWidgets", \.themeIncludeWidgets, .widgets), .init("menuBarTint", \.menuBarTint, .wallpaper), .init("themeMenuBar", \.themeMenuBar), .init("appleLogo", \.menuBarAppleStyle),
        // Dock and taskbar
        .init("dockOnly", \.dockOnly, .dockOnly), .init("macDock", \.dockUseMacDock), .init("dockAutoHide", \.dockAutoHide), .init("magnification", \.dockMagnification),
        .init("transparency", \.dockTransparency), .init("windowsClear", \.dockFix), .init("indicators", \.dockShowRunningApps),
        .init("badges", \.dockBadges), .init("clock24", \.clockUse24Hour), .init("downloads", \.dockShowDownloads), .init("applications", \.dockShowApplications),
        .init("minimizeIntoApp", \.dockMinimizeIntoAppIcon),
        .init("stripSide", \.controlStripSide, .strip), .init("stripSize", \.controlStripScale, .strip),
        .init("dockMacOS6", \.macos6UseDock, .reapply), .init("dockMacOS9", \.macos9UseDock, .reapply), .init("dockBeOS", \.beosUseDock, .reapply),
        // Windows and appearance
        .init("scheme98", \.win98Scheme, .reapply), .init("gemResolution", \.gemResolution),
        .init("borders", \.themeWindowBorders), .init("titleBars", \.themeTitleBars), .init("moving", \.titleBarDragMode),
        .init("exceptions", \.themeTitleBarsExcludedApps), .init("matchFirefox", \.matchFirefox), .init("matchAppearance", \.themeAdaptAppearance, .appearance),
        .init("matchCursor", \.themeAdaptCursor, .cursor), .init("cursorSize", \.xpCursorSize, .cursor),
        .init("terminal", \.themeTerminalProfile, .terminal), .init("classicFinder", \.themeApplySystemTweaks, .tweaks), .init("systemIcons", \.applySystemIcons),
        .init("hideNotch", \.hideNotch, .notch),
        // Startup sequence, and the Windows sounds beside it
        .init("bootDefault", \.bootPhaseMode), .init("sounds", \.sounds.enabled),
        // Theme extras
        .init("snap", \.win7Snap), .init("shake", \.win7Shake), .init("peek", \.win7Peek), .init("messenger", \.trayMessenger, .reapply), .init("p120", \.win95HardwareSim), .init("p120parts", \.win95Hardware),
        .init("hardware", \.gamingPCHardware),
        .init("pacman", \.pacmanAnimationEnabled), .init("pacmanClock", \.pacmanClockMode), .init("slayerSize", \.slayerScale),
        .init("slayerSpeed", \.slayerRunSpeed), .init("slayerCombat", \.slayerCombat), .init("slayerWeapon", \.slayerWeapon),
        .init("slayerDirection", \.slayerDirection), .init("doom", \.doomLaunchTarget),
    ] + WindowsSounds.Event.allCases.map { .init("windows-" + $0.rawValue, $0.setting) }
}

/// A record as it was read, and the same one as the user wants it.
struct LookDraft<Root> {
    var base: Root
    var draft: Root
    /// Values somebody else changed while the draft had its own: the new one shows, and the user
    /// decides again.
    var conflicts: Set<String> = []

    init(_ now: Root) { base = now; draft = now }

    func changed(_ fields: [LookField<Root>]) -> [LookField<Root>] { fields.filter { !$0.same(base, draft) } }

    /// Takes in what changed outside since `base` was read, value by value.
    mutating func rebase(_ now: Root, _ fields: [LookField<Root>]) {
        for f in fields where !f.same(base, now) {
            if f.merge(&draft, base, now) { conflicts.insert(f.id) }
            f.copy(&base, now)
        }
    }
}

/// The desktop picture under a theme.
enum LookWallpaper: Equatable {
    case standard, bundled(String), keep, own(String)

    /// The own picture wins, as in `ThemeManager.applyWallpaper`, except over "keep".
    init(override: String?, custom: String?) {
        if override == ThemeManager.ownWallpaper { self = .keep }
        else if let custom { self = .own(custom) }
        else if let override { self = .bundled(override) }
        else { self = .standard }
    }
    var stored: (override: String?, custom: String?) {
        switch self {
        case .standard: return (nil, nil)
        case .bundled(let file): return (file, nil)
        case .keep: return (ThemeManager.ownWallpaper, nil)
        case .own(let path): return (nil, path)
        }
    }
}

/// What the page changes for one theme.
struct LookTheme: Equatable {
    /// Nil: the theme's icons and the Finder's lie on the desktop together, and the row asks.
    var source: AppSettings.DesktopSource?
    var removed: Set<String>
    var sidebar: Bool
    var wallpaper: LookWallpaper
    var style: WindowsAppearance?
    var scales: AppSettings.IconScales
    /// A `BootPhaseMode`'s raw value; nil: the choice for all themes.
    var boot: String?
    /// How the picture lies on a Windows desktop; nil: filling it.
    var position: String? = nil
    /// Light, Dark or the Mac's own, where the theme has a dark look.
    var mode: AquaDark.Mode? = nil
    /// The screen edge the dock stands at; nil: the theme's.
    var dockPosition: String? = nil
    /// Pictures of the user's own for apps in the dock: bundle id → file.
    var icons: [String: String] = [:]
    /// The Printer on this theme's desktop (document 60).
    var printer = false

    static let fields: [LookField<LookTheme>] = [
        .init("source", \.source), .init(selection: "widgets", \.removed), .init("sidebar", \.sidebar), .init("wallpaper", \.wallpaper),
        .init("style", \.style), .init("size", \.scales), .init("boot", \.boot),
        .init("position", \.position), .init("mode", \.mode), .init("dockPosition", \.dockPosition), .init("icons", \.icons),
        .init("printer", \.printer),
    ]
}

/// What it changes for all of them: one shared draft per session.
struct LookGlobal: Equatable {
    var bios: BIOSPrefs
    /// The desktop clock was not closed by the user; on show only with the theme's widgets.
    var clock: Bool
    /// What is in the taskbar or Dock, in its order: bundle ids and folders (`DockApp.bundleID`).
    var pins: [String]
    var options: [PartialKeyPath<AppSettings>: AnyHashable] = [:]

    static let fields: [LookField<LookGlobal>] = [
        .init("setupKey", \.bios.setupKey), .init("quickPOST", \.bios.quickPOST), .init("floppySeek", \.bios.floppySeek),
        .init("biosValues", \.bios.values), .init("clock", \.clock), .init(list: "pins", \.pins),
    ] + LookOption.all.map { o in .init(o.id, \.options[o.path]) }
}

/// The source in force before one was chosen: what is to be seen on the desktop now.
enum LookSource {
    static func derived(themeIcons: Bool, finderIcons: Bool) -> AppSettings.DesktopSource? {
        if themeIcons && finderIcons { return nil }
        return themeIcons || !finderIcons ? .widgets : .finder
    }
}

/// Where the page's values come from and go to; the tests put a dictionary in its place.
protocol LookStore {
    var activeThemeID: String? { get }
    /// The theme to show while none is on: the one that was on last.
    var lastThemeID: String? { get }
    func read(_ theme: ThemeBundle) -> LookTheme
    func readGlobal() -> LookGlobal
    /// Writes the named values only and dresses the desktop again where it shows them. Returns
    /// what went wrong, for the desktop row.
    func write(_ theme: ThemeBundle, from base: LookTheme, to draft: LookTheme, fields: Set<String>) -> String?
    /// `switching`: the theme that is on is about to change, so it is not dressed again for this.
    func writeGlobal(_ draft: LookGlobal, base: LookGlobal, fields: Set<String>, switching: Bool)
    func activate(_ theme: ThemeBundle)
    func deactivate()
}

/// The page's state: a draft per theme, one for what all themes share, and the theme on show.
/// Lives as long as RetroMac, so leaving the page and coming back loses nothing.
final class LookSession: ObservableObject {
    static let shared = LookSession(store: LiveLookStore())

    enum Page: String, CaseIterable { case overview, desktop, dock, windows, startup, extras }

    let store: LookStore
    @Published private(set) var theme: ThemeBundle?
    @Published private(set) var themes: [String: LookDraft<LookTheme>] = [:]
    @Published private(set) var global: LookDraft<LookGlobal>
    @Published var page = Page.overview
    /// The theme on or off, where that is wanted other than it is.
    @Published private var wish: Bool?
    /// The theme that was on when it was last looked: the page goes along when that changes.
    private var seen: String?
    /// Why the last change of the desktop's source did not take.
    @Published private(set) var sourceError: String?
    /// Goes up whenever the theme on show changes: a sound, a boot preview and an open chooser end.
    @Published private(set) var turn = 0

    init(store: LookStore) {
        self.store = store
        global = LookDraft(store.readGlobal())
    }

    var id: String { theme?.stableID ?? "" }
    var isActiveTheme: Bool { theme != nil && theme?.stableID == store.activeThemeID }
    /// The theme on or off, as wanted.
    var on: Bool {
        get { wish ?? (store.activeThemeID != nil) }
        set { wish = newValue == (store.activeThemeID != nil) ? nil : newValue }
    }

    var draft: LookTheme {
        get { themes[id]?.draft ?? LookTheme(source: .widgets, removed: [], sidebar: false, wallpaper: .standard, style: nil,
                                             scales: .init(dock: 1, desktop: 1, linked: true), boot: nil) }
        set {
            guard var t = themes[id] else { return }
            if t.draft.source != newValue.source { sourceError = nil }
            for f in LookTheme.fields where !f.same(t.draft, newValue) { t.conflicts.remove(f.id) }   // decided again
            t.draft = newValue
            themes[id] = t
        }
    }
    var all: LookGlobal {
        get { global.draft }
        set {
            for f in LookGlobal.fields where !f.same(global.draft, newValue) { global.conflicts.remove(f.id) }
            global.draft = newValue
            dress()
        }
    }
    /// A plain setting as the draft has it.
    subscript<V: Hashable>(_ path: ReferenceWritableKeyPath<AppSettings, V>) -> V {
        get { all.options[path]?.base as? V ?? AppSettings.shared[keyPath: path] }
        set {
            assert(LookOption.all.contains { $0.path == path }, "only what LookOption lists is ever written")
            all.options[path] = AnyHashable(newValue)
        }
    }
    /// The dock variant and scheme of the draft, on the page's own copy of the theme.
    var variants: ThemeManager.DockVariants {
        .init(win98Scheme: self[\.win98Scheme], macos6Dock: self[\.macos6UseDock], macos9Dock: self[\.macos9UseDock], beosDock: self[\.beosUseDock])
    }
    private func dress() { if let theme { ThemeManager.shared.applyDockVariants(to: theme, variants) } }
    /// The value that came from outside is the one wanted.
    func settle(_ ids: String...) {
        for i in ids { global.conflicts.remove(i); themes[id]?.conflicts.remove(i) }
    }
    func conflict(_ ids: String...) -> Bool {
        ids.contains { global.conflicts.contains($0) || themes[id]?.conflicts.contains($0) == true }
    }

    /// The theme itself goes on, off, or for another one.
    private var switches: Bool { on ? !isActiveTheme : store.activeThemeID != nil }
    /// How many things Apply would do.
    var pending: Int {
        guard theme != nil else { return 0 }
        return (switches ? 1 : 0) + (themes[id]?.changed(LookTheme.fields).count ?? 0) + global.changed(LookGlobal.fields).count
    }
    var hasChanges: Bool { pending > 0 }
    /// A draft of any theme, for the question when the page is left.
    var hasOpenDrafts: Bool { hasChanges || themes.values.contains { !$0.changed(LookTheme.fields).isEmpty } }

    /// Reads the settings again: what changed outside goes into the drafts, value by value.
    func refresh() {
        if wish == (store.activeThemeID != nil) { wish = nil }
        let now = store.activeThemeID ?? store.lastThemeID
        // Switched from the menu: the page shows that theme, unless something is being changed here.
        if theme == nil || (theme?.stableID == seen && now != seen && wish == nil && themes[id]?.changed(LookTheme.fields).isEmpty ?? true) {
            let before = theme?.stableID
            theme = now.flatMap(lookup).map(Self.own)
            if before != nil, before != theme?.stableID { turn += 1 }
        }
        seen = now
        for (id, var t) in themes {
            guard let bundle = bundle(id) else { themes[id] = nil; continue }
            t.rebase(store.read(bundle), LookTheme.fields)
            if themes[id] != t { themes[id] = t }
        }
        if let theme, themes[theme.stableID] == nil { themes[theme.stableID] = LookDraft(store.read(theme)) }
        var g = global
        g.rebase(store.readGlobal(), LookGlobal.fields)
        if g != global { global = g }
        dress()
    }
    /// A copy of the page's own: its variant follows the draft, and the desktop's does not.
    private static func own(_ b: ThemeBundle) -> ThemeBundle { (try? ThemeBundle(url: b.url, isBuiltIn: b.isBuiltIn)) ?? b }

    /// The tests' themes are not in the theme manager's list.
    var lookup: (String) -> ThemeBundle? = { ThemeManager.shared.theme(for: $0) }
    private func bundle(_ id: String) -> ThemeBundle? { theme?.stableID == id ? theme : lookup(id) }

    /// Shows `bundle` with its stored values, or with the draft it already has here.
    func choose(_ bundle: ThemeBundle) {
        on = true
        guard bundle.stableID != theme?.stableID else { return }
        theme = Self.own(bundle)
        sourceError = nil
        turn += 1
        refresh()
    }

    /// Back to the theme that is on (or was last), all drafts gone.
    func discard() {
        themes = [:]
        wish = nil
        global = LookDraft(store.readGlobal())
        theme = (store.activeThemeID ?? store.lastThemeID).flatMap(lookup).map(Self.own)
        sourceError = nil
        turn += 1
        refresh()
    }

    /// Applies the theme on show, and nothing of the other drafts. False when something changed
    /// outside in the meantime and is to be decided again first, or when macOS refused the desktop's
    /// source: that choice stays open, with `sourceError` saying why.
    @discardableResult
    func apply() -> Bool {
        guard let theme else { return false }
        refresh()
        guard let t = themes[theme.stableID], t.conflicts.isEmpty, global.conflicts.isEmpty else { return false }
        sourceError = nil
        // The BIOS and the options before the theme comes on, whose boot and desktop use them; what
        // a new theme brings itself (its Apple logo, its own icon for what is pinned) after it.
        let switching = switches, wanted = on
        let shared = Set(global.changed(LookGlobal.fields).map(\.id)), late = shared.intersection(["pins", "appleLogo"])
        if shared != late { store.writeGlobal(global.draft, base: global.base, fields: shared.subtracting(late), switching: switching) }
        let mine = Set(t.changed(LookTheme.fields).map(\.id))
        let error = mine.isEmpty ? nil : store.write(theme, from: t.base, to: t.draft, fields: mine)
        if switching { wanted ? store.activate(theme) : store.deactivate() }
        wish = nil
        if !late.isEmpty {
            let store = store, picked = global   // the theme comes on once it is dark
            SplashController.shared.onceDark { store.writeGlobal(picked.draft, base: picked.base, fields: late, switching: false) }
        }
        global = LookDraft(store.readGlobal())
        var now = LookDraft(store.read(theme))
        if error != nil { now.draft.source = t.draft.source }
        themes[theme.stableID] = now
        sourceError = error
        return error == nil
    }

    /// A theme's file is gone, and with it what was open for it.
    func forget(_ id: String) {
        themes[id] = nil
        if theme?.stableID == id { theme = nil }
        refresh()
    }

    /// Settings closes or another page opens: a sound or a boot on show ends.
    func endPreviews() { turn += 1 }

    /// Before the page is left: what becomes of changes not applied. False: it stays.
    func mayLeave() -> Bool {
        guard hasOpenDrafts else { return true }
        let alert = NSAlert()
        alert.messageText = hasChanges ? String(format: L("Apply the changes for %@?"), ThemeManager.displayName(for: theme?.name ?? "", marker: false))
                                       : L("Discard the changes to the other themes?")
        alert.informativeText = L("Nothing on your desktop has changed so far. Apps and games you installed stay either way.")
        if hasChanges { alert.addButton(withTitle: L("Apply")) }
        alert.addButton(withTitle: L("Discard"))
        alert.addButton(withTitle: L("Keep Editing")).keyEquivalent = "\u{1b}"
        let answer = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue + (hasChanges ? 0 : 1)
        switch answer {
        case 0:
            let done = apply()
            if let sourceError { MenuKeyboard.announce(sourceError) }
            return done
        case 1: discard(); return true
        default: return false
        }
    }

    /// This page from elsewhere, with the theme and the part of it that are meant.
    func open(themeID: String? = nil, page: Page = .overview) {
        if let t = themeID.flatMap(lookup) { choose(t) }
        self.page = page
        AppSettings.shared.lastSettingsTab = SettingsTab.look.rawValue
    }
}

extension LookDraft: Equatable where Root: Equatable {}

// MARK: - The real settings

struct LiveLookStore: LookStore {
    private var settings: AppSettings { .shared }

    var activeThemeID: String? { settings.dockEnabled ? ThemeManager.shared.activeTheme?.stableID : nil }
    var lastThemeID: String? { ThemeManager.shared.activeTheme?.stableID ?? ThemeManager.shared.theme(for: settings.dockTheme)?.stableID }

    func read(_ theme: ThemeBundle) -> LookTheme {
        let id = theme.stableID, cfg = theme.config
        let saved = DesktopStore.load(theme: cfg.settingsKey)
        let stored = settings.themeDesktopSource[id].flatMap(AppSettings.DesktopSource.init(rawValue:))
        // GEM draws its drives and the Trash itself.
        let icons = cfg.chrome?.style == "gem" || DesktopIconsController.hasIcons(entries: DesktopIconsController.entries(for: theme).filter { !saved.removed.contains($0.name) }, saved: saved, config: cfg)
        let wallpaper = LookWallpaper(override: settings.themeWallpaperOverrides[id], custom: settings.themeCustomWallpaper[id])
        // Another theme's source does not count for this one: the Finder as the user had it.
        let finder = !settings.hideDesktopIcons && SystemUIHelper.userShowsDesktopIcons
        return LookTheme(
            source: stored ?? LookSource.derived(themeIcons: icons, finderIcons: finder),
            removed: Set(saved.removed), sidebar: cfg.sidebar != nil && !SidebarController.isClosed(themeID: cfg.id),
            wallpaper: wallpaper == .bundled(cfg.wallpaper ?? "") ? .standard : wallpaper,
            style: WindowsAppearance.Era(rawValue: id).map { WindowsAppearance.chosen($0) ?? WindowsAppearance($0) },
            scales: settings.iconScales(forTheme: cfg.settingsKey, sizeSteps: cfg.dock.taskbarProfile == "classic"),
            boot: settings.themeBootPhase[id], position: settings.themeWallpaperPosition[id],
            mode: AquaDark.Theme(rawValue: id).map(AquaDark.mode), dockPosition: settings.themeDockPositionOverride[id],
            icons: ThemeManager.shared.customIcons(themeID: id), printer: DesktopIconsController.printerOn(saved, config: cfg))
    }

    func readGlobal() -> LookGlobal {
        LookGlobal(bios: settings.bios, clock: !ClockWidgetController.shared.userHidden, pins: AppManager.shared.apps.map(\.bundleID),
                   options: Dictionary(uniqueKeysWithValues: LookOption.all.map { ($0.path, $0.read(settings)) }))
    }

    func write(_ theme: ThemeBundle, from base: LookTheme, to draft: LookTheme, fields: Set<String>) -> String? {
        let id = theme.stableID, key = theme.config.settingsKey, on = activeThemeID == id
        let sourceBefore = settings.themeDesktopSource[id]
        if fields.contains("widgets") {
            // Only the names touched here, in a record read just now: positions, shortcuts, icons
            // of the user's own and names this version does not know stay.
            var saved = DesktopStore.load(theme: key)
            let touched = base.removed.symmetricDifference(draft.removed)
            saved.removed = saved.removed.filter { !touched.contains($0) } + touched.intersection(draft.removed).sorted()
            DesktopStore.save(saved, theme: key)
        }
        if fields.contains("printer") {
            var saved = DesktopStore.load(theme: key)
            saved.printer = draft.printer
            DesktopStore.save(saved, theme: key)
        }
        if fields.contains("sidebar") { SidebarController.setClosed(!draft.sidebar, themeID: theme.config.id) }
        if fields.contains("wallpaper") {
            (settings.themeWallpaperOverrides[id], settings.themeCustomWallpaper[id]) = draft.wallpaper.stored
        }
        if fields.contains("style"), let style = draft.style { WindowsAppearance.save(style) }
        if fields.contains("size") { settings.setIconScales(draft.scales, forTheme: key) }
        if fields.contains("boot") { settings.themeBootPhase[id] = draft.boot }
        if fields.contains("position") { settings.themeWallpaperPosition[id] = draft.position }
        if fields.contains("dockPosition") { settings.themeDockPositionOverride[id] = draft.dockPosition }
        if fields.contains("mode"), let mode = draft.mode, let aqua = AquaDark.Theme(rawValue: id) { AquaDark.choose(mode, for: aqua) }
        if fields.contains("icons") {
            for app in Set(base.icons.keys).union(draft.icons.keys) where base.icons[app] != draft.icons[app] {
                ThemeManager.shared.setCustomIcon(for: app, path: draft.icons[app], themeID: id)
            }
        }
        if fields.contains("source") { settings.themeDesktopSource[id] = draft.source?.rawValue }
        guard on else { return nil }   // the rest comes with the theme itself

        if !fields.isDisjoint(with: ["wallpaper", "position"]), !settings.dockOnly {
            ThemeManager.shared.applyWallpaper()
        }
        if fields.contains("style") { WindowsAppearance.refresh() }
        if fields.contains("printer"), theme.config.programManager != nil { ProgramManagerController.shared.update() }
        guard !fields.isDisjoint(with: ["source", "widgets", "sidebar", "printer"]) else { return nil }
        return Self.dressDesktop(themeID: id, newSource: fields.contains("source"), before: sourceBefore)
    }

    /// The layer on show goes first, then the other one comes; what macOS refuses is undone.
    private static func dressDesktop(themeID: String, newSource: Bool, before: String?) -> String? {
        func layers() {
            DesktopIconsController.shared.update()
            SidebarController.shared.update()
            GEMDesktopController.shared.update()
            AppDelegate.shared?.applyThemeWidgetsNow()
            if AppSettings.shared.activeDesktopSource == .finder { CPUMonitorController.shared.close() }
        }
        guard newSource else { layers(); return nil }
        let finder = AppSettings.shared.activeDesktopSource == .finder
        if finder { layers() }
        guard SystemUIHelper.syncDesktopSource() else {
            AppSettings.shared.themeDesktopSource[themeID] = before
            SystemUIHelper.syncDesktopSource()
            layers()
            return L("macOS did not let RetroMac change the Finder\u{2019}s desktop icons. Nothing was switched.")
        }
        if !finder { layers() }
        return nil
    }

    func writeGlobal(_ draft: LookGlobal, base: LookGlobal, fields: Set<String>, switching: Bool) {
        var now = readGlobal()
        for f in LookGlobal.fields where fields.contains(f.id) && f.id != "pins" { f.copy(&now, draft) }
        if now.bios != settings.bios { settings.bios = now.bios }
        let options = LookOption.all.filter { fields.contains($0.id) }
        for o in options { if let v = draft.options[o.path] { o.write(settings, v) } }
        if fields.contains("clock") { ClockWidgetController.shared.userHidden = !draft.clock }
        var after = Set(options.map(\.after))
        if fields.contains("clock") { after.insert(.widgets) }
        for a in after { follow(a, switching: switching) }
        if fields.contains("pins") { pin(draft.pins, base: base.pins) }
    }

    /// What a written option sets off. Taking something back happens always; putting it on is
    /// left to the theme that comes on, where one does.
    private func follow(_ after: LookOption.After, switching: Bool) {
        let theme = settings.dockEnabled ? ThemeManager.shared.activeTheme : nil, cfg = switching ? nil : theme?.config
        switch after {
        case .none: break
        case .reapply:
            if !switching, let theme { ThemeManager.shared.setActiveTheme(name: theme.baseConfig.name, applyWallpaper: !settings.dockOnly) }
        case .wallpaper: if cfg != nil, !settings.dockOnly { ThemeManager.shared.applyWallpaper() }
        case .widgets: if !switching { AppDelegate.shared?.applyThemeWidgetsNow() }
        case .strip: ControlStripController.shared.layout()
        case .dockOnly: AppDelegate.shared?.refreshDockOnlyScope()
        case .appearance:
            if !settings.themeAdaptAppearance { AppearanceAdapter.restore() } else if let cfg { AppearanceAdapter.apply(for: cfg) }
        case .cursor:
            if !settings.themeAdaptCursor { CursorThemeManager.shared.restore() } else if let cfg { CursorThemeManager.shared.apply(for: cfg) }
        case .terminal:
            if !settings.themeTerminalProfile { TerminalThemer.restore() } else if let cfg { TerminalThemer.apply(forThemeNamed: cfg.name) }
        case .tweaks:
            if !settings.themeApplySystemTweaks { SystemTweaksAdapter.restore() }
            else if let cfg, let theme {
                SystemTweaksAdapter.apply(for: cfg, isBuiltIn: theme.isBuiltIn)
                SystemTweaksAdapter.offerAppRestartIfNeeded(for: cfg)
            }
        case .notch: if !settings.hideNotch || cfg != nil { NotchHider.sync() }
        }
    }

    private func pin(_ pins: [String], base: [String]) {
        let apps = AppManager.shared
        for id in pins where !base.contains(id) {
            if id == Ferramp.bundleID {
                Ferramp.setPinned(true)
                // Pinned again once it has been installed.
                if NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) == nil { Ferramp.openOrOffer { Ferramp.setPinned(true) } }
            }
            else if id.hasPrefix(DockApp.folderPrefix) { apps.addFolder(path: String(id.dropFirst(DockApp.folderPrefix.count))) }
            else { apps.addApp(bundleID: id) }
        }
        for id in base where !pins.contains(id) {
            id == Ferramp.bundleID ? Ferramp.setPinned(false) : apps.removeApp(bundleID: id)
        }
        apps.setOrder(bundleIDs: pins)
    }

    func activate(_ theme: ThemeBundle) { AppDelegate.shared?.showTheme(theme.stableID) }
    /// The dock controller takes down what is on screen; the Mac's own settings come back here, as
    /// from the menu: scroll bars, corners, light and dark, the Finder's view stayed until RetroMac quit.
    func deactivate() {
        settings.dockEnabled = false
        ThemeManager.shared.clearActiveTheme()   // or the next display change puts the theme's back
        ThemeManager.shared.restoreWallpapers()
    }
}
