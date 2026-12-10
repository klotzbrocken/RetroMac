import AppKit
import Combine

// "Make the look complete": what the page may change, held apart from the settings until Apply.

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

    static let fields: [LookField<LookTheme>] = [
        .init("source", \.source), .init(selection: "widgets", \.removed), .init("sidebar", \.sidebar), .init("wallpaper", \.wallpaper),
        .init("style", \.style), .init("size", \.scales), .init("boot", \.boot),
    ]
}

/// What it changes for all of them: one shared draft per session.
struct LookGlobal: Equatable {
    var sounds: SoundPrefs
    var bios: BIOSPrefs
    var clock: Bool
    /// Apps in the taskbar or Dock, by bundle id.
    var pins: Set<String>

    static let fields: [LookField<LookGlobal>] = [
        .init("sounds", \.sounds.enabled), .init("volume", \.sounds.volume), .init("keyboard", \.sounds.keyboard.enabled),
        .init("drive", \.sounds.drive.enabled), .init("fan", \.sounds.fan.enabled), .init("device", \.sounds.deviceSounds),
        .init("setupKey", \.bios.setupKey), .init("quickPOST", \.bios.quickPOST), .init("floppySeek", \.bios.floppySeek),
        .init("biosValues", \.bios.values), .init("clock", \.clock), .init(selection: "pins", \.pins),
    ]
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
    func read(_ theme: ThemeBundle) -> LookTheme
    func readGlobal() -> LookGlobal
    /// Writes the named values only and dresses the desktop again where it shows them. Returns
    /// what went wrong, for the desktop row.
    func write(_ theme: ThemeBundle, from base: LookTheme, to draft: LookTheme, fields: Set<String>) -> String?
    func writeGlobal(_ draft: LookGlobal, base: LookGlobal, fields: Set<String>)
    func activate(_ theme: ThemeBundle)
}

/// The page's state: a draft per theme, one for what all themes share, and the theme on show.
/// Lives as long as RetroMac, so leaving the page and coming back loses nothing.
final class LookSession: ObservableObject {
    static let shared = LookSession(store: LiveLookStore())

    enum Page: String, CaseIterable { case look, sound, apps }

    let store: LookStore
    @Published private(set) var theme: ThemeBundle?
    @Published private(set) var themes: [String: LookDraft<LookTheme>] = [:]
    @Published private(set) var global: LookDraft<LookGlobal>
    @Published var page = Page.look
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

    var draft: LookTheme {
        get { themes[id]?.draft ?? LookTheme(source: .widgets, removed: [], sidebar: false, wallpaper: .standard, style: nil,
                                             scales: .init(dock: 1, desktop: 1, linked: true), boot: nil) }
        set {
            guard var t = themes[id] else { return }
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
        }
    }
    /// The value that came from outside is the one wanted.
    func settle(_ ids: String...) {
        for i in ids { global.conflicts.remove(i); themes[id]?.conflicts.remove(i) }
    }
    func conflict(_ ids: String...) -> Bool {
        ids.contains { global.conflicts.contains($0) || themes[id]?.conflicts.contains($0) == true }
    }

    /// Another theme than the one that is on, or any value that differs: Apply has something to do.
    var hasChanges: Bool {
        guard theme != nil else { return false }
        return !isActiveTheme || !(themes[id]?.changed(LookTheme.fields).isEmpty ?? true) || !global.changed(LookGlobal.fields).isEmpty
    }
    /// A draft of any theme, for the question when the page is left.
    var hasOpenDrafts: Bool { hasChanges || themes.values.contains { !$0.changed(LookTheme.fields).isEmpty } }

    /// Reads the settings again: what changed outside goes into the drafts, value by value.
    func refresh() {
        if theme == nil, let active = store.activeThemeID { theme = ThemeManager.shared.theme(for: active) }
        for (id, var t) in themes {
            guard let bundle = bundle(id) else { themes[id] = nil; continue }
            t.rebase(store.read(bundle), LookTheme.fields)
            if themes[id] != t { themes[id] = t }
        }
        if let theme, themes[theme.stableID] == nil { themes[theme.stableID] = LookDraft(store.read(theme)) }
        var g = global
        g.rebase(store.readGlobal(), LookGlobal.fields)
        if g != global { global = g }
    }

    /// The tests' themes are not in the theme manager's list.
    var lookup: (String) -> ThemeBundle? = { ThemeManager.shared.theme(for: $0) }
    private func bundle(_ id: String) -> ThemeBundle? { theme?.stableID == id ? theme : lookup(id) }

    /// Shows `bundle` with its stored values, or with the draft it already has here.
    func choose(_ bundle: ThemeBundle) {
        guard bundle.stableID != theme?.stableID else { return }
        ThemeManager.shared.applyDockVariants(to: bundle)
        theme = bundle
        sourceError = nil
        turn += 1
        refresh()
    }

    /// Back to the theme that is on, all drafts gone.
    func discard() {
        themes = [:]
        global = LookDraft(store.readGlobal())
        theme = store.activeThemeID.flatMap(lookup)
        sourceError = nil
        turn += 1
        refresh()
    }

    /// Applies the theme on show, and nothing of the other drafts. False when something changed
    /// outside in the meantime and is to be decided again first.
    @discardableResult
    func apply() -> Bool {
        guard let theme else { return false }
        refresh()
        guard let t = themes[theme.stableID], t.conflicts.isEmpty, global.conflicts.isEmpty else { return false }
        sourceError = nil
        // The sounds and the BIOS before the theme comes on, whose boot uses them; what is pinned
        // after it, with the new theme's own icon.
        let shared = Set(global.changed(LookGlobal.fields).map(\.id)), pins = shared.intersection(["pins"])
        if shared != pins { store.writeGlobal(global.draft, base: global.base, fields: shared.subtracting(pins)) }
        let mine = Set(t.changed(LookTheme.fields).map(\.id))
        let error = mine.isEmpty ? nil : store.write(theme, from: t.base, to: t.draft, fields: mine)
        if !isActiveTheme { store.activate(theme) }
        if !pins.isEmpty { store.writeGlobal(global.draft, base: global.base, fields: pins) }
        global = LookDraft(store.readGlobal())
        themes[theme.stableID] = LookDraft(store.read(theme))
        sourceError = error
        return true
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
        case 0: return apply()
        case 1: discard(); return true
        default: return false
        }
    }

    /// Settings › Themes' button: this page with the theme picked there.
    func open(themeID: String?) {
        if let t = themeID.flatMap(lookup) { choose(t) }
        AppSettings.shared.lastSettingsTab = SettingsTab.look.rawValue
    }
}

extension LookDraft: Equatable where Root: Equatable {}

// MARK: - The real settings

struct LiveLookStore: LookStore {
    private var settings: AppSettings { .shared }

    var activeThemeID: String? { settings.dockEnabled ? ThemeManager.shared.activeTheme?.stableID : nil }

    func read(_ theme: ThemeBundle) -> LookTheme {
        let id = theme.stableID, cfg = theme.config
        let saved = DesktopStore.load(theme: cfg.settingsKey)
        let stored = settings.themeDesktopSource[id].flatMap(AppSettings.DesktopSource.init(rawValue:))
        // GEM draws its drives and the Trash itself.
        let icons = cfg.chrome?.style == "gem" || DesktopIconsController.hasIcons(entries: DesktopIconsController.entries(for: theme).filter { !saved.removed.contains($0.name) }, saved: saved)
        let wallpaper = LookWallpaper(override: settings.themeWallpaperOverrides[id], custom: settings.themeCustomWallpaper[id])
        // Another theme's source does not count for this one: the Finder as the user had it.
        let finder = !settings.hideDesktopIcons && SystemUIHelper.userShowsDesktopIcons
        return LookTheme(
            source: stored ?? LookSource.derived(themeIcons: icons, finderIcons: finder),
            removed: Set(saved.removed), sidebar: cfg.sidebar != nil && !SidebarController.isClosed(themeID: cfg.id),
            wallpaper: wallpaper == .bundled(cfg.wallpaper ?? "") ? .standard : wallpaper,
            style: WindowsAppearance.Era(rawValue: id).map { WindowsAppearance.chosen($0) ?? WindowsAppearance($0) },
            scales: settings.iconScales(forTheme: cfg.settingsKey, sizeSteps: cfg.dock.taskbarProfile == "classic"),
            boot: settings.themeBootPhase[id])
    }

    func readGlobal() -> LookGlobal {
        LookGlobal(sounds: settings.sounds, bios: settings.bios,
                   clock: settings.themeIncludeWidgets && !ClockWidgetController.shared.userHidden,
                   pins: Set(AppManager.shared.apps.filter { !$0.isFolder }.map(\.bundleID)))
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
        if fields.contains("sidebar") { SidebarController.setClosed(!draft.sidebar, themeID: theme.config.id) }
        if fields.contains("wallpaper") {
            (settings.themeWallpaperOverrides[id], settings.themeCustomWallpaper[id]) = draft.wallpaper.stored
        }
        if fields.contains("style"), let style = draft.style { WindowsAppearance.save(style) }
        if fields.contains("size") { settings.setIconScales(draft.scales, forTheme: key) }
        if fields.contains("boot") { settings.themeBootPhase[id] = draft.boot }
        if fields.contains("source") { settings.themeDesktopSource[id] = draft.source?.rawValue }
        guard on else { return nil }   // the rest comes with the theme itself

        if fields.contains("wallpaper"), !settings.dockOnly {
            ThemeManager.shared.applyWallpaper()
        }
        if fields.contains("style") { WindowsAppearance.refresh() }
        guard !fields.isDisjoint(with: ["source", "widgets", "sidebar"]) else { return nil }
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

    func writeGlobal(_ draft: LookGlobal, base: LookGlobal, fields: Set<String>) {
        var sounds = settings.sounds, bios = settings.bios, current = LookGlobal(sounds: sounds, bios: bios, clock: draft.clock, pins: draft.pins)
        for f in LookGlobal.fields where fields.contains(f.id) { f.copy(&current, draft) }
        (sounds, bios) = (current.sounds, current.bios)
        if sounds != settings.sounds { settings.sounds = sounds }
        if bios != settings.bios { settings.bios = bios }
        if fields.contains("clock") {
            settings.themeIncludeWidgets = draft.clock
            if draft.clock { ClockWidgetController.shared.userHidden = false }
            AppDelegate.shared?.applyThemeWidgetsNow()
        }
        if fields.contains("pins") {
            for id in draft.pins.subtracting(base.pins) {
                id == ReAmpHelper.bundleID ? ReAmpHelper.setPinned(true) : AppManager.shared.addApp(bundleID: id)
            }
            for id in base.pins.subtracting(draft.pins) {
                id == ReAmpHelper.bundleID ? ReAmpHelper.setPinned(false) : AppManager.shared.removeApp(bundleID: id)
            }
        }
    }

    func activate(_ theme: ThemeBundle) { AppDelegate.shared?.showTheme(theme.stableID) }
}
