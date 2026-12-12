import XCTest
@testable import RetroMac

/// "Complete the look": nothing is written before Apply, and Apply writes what was changed.
final class LookDraftTests: XCTestCase {
    private static let themesDir = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources/Themes")
    private func theme(_ folder: String) throws -> ThemeBundle {
        try ThemeBundle(url: Self.themesDir.appendingPathComponent(folder + ".retromactheme"), isBuiltIn: true)
    }

    private final class FakeStore: LookStore {
        var refusal: String?   // macOS does not let the Finder's icons change
        var activeThemeID: String?
        var lastThemeID: String?
        var themes: [String: LookTheme] = [:]
        var all = LookGlobal(bios: BIOSPrefs(), clock: false, pins: ["a"], options: [\.dockMagnification: AnyHashable(true), \.win98Scheme: AnyHashable("")])
        var writes: [String] = []
        func read(_ t: ThemeBundle) -> LookTheme {
            themes[t.stableID] ?? LookTheme(source: .widgets, removed: [], sidebar: false, wallpaper: .standard,
                                            style: WindowsAppearance.Era(rawValue: t.stableID).map { WindowsAppearance($0) },
                                            scales: .init(dock: 1, desktop: 1, linked: true), boot: nil)
        }
        func readGlobal() -> LookGlobal { all }
        func write(_ t: ThemeBundle, from base: LookTheme, to draft: LookTheme, fields: Set<String>) -> String? {
            writes.append(t.name + ":" + fields.sorted().joined(separator: ","))
            var now = read(t)
            for f in LookTheme.fields where fields.contains(f.id) && !(refusal != nil && f.id == "source") { f.copy(&now, draft) }
            themes[t.stableID] = now
            return fields.contains("source") ? refusal : nil
        }
        func writeGlobal(_ draft: LookGlobal, base: LookGlobal, fields: Set<String>, switching: Bool) {
            writes.append("all:" + fields.sorted().joined(separator: ","))
            for f in LookGlobal.fields where fields.contains(f.id) { f.copy(&all, draft) }
        }
        func activate(_ t: ThemeBundle) { writes.append("on:" + t.name); activeThemeID = t.stableID }
        func deactivate() { writes.append("off"); activeThemeID = nil }
    }

    private func session() throws -> (LookSession, FakeStore, xp: ThemeBundle, seven: ThemeBundle) {
        let xp = try theme("WindowsXP"), seven = try theme("Windows7"), store = FakeStore()
        let s = LookSession(store: store)
        s.lookup = { id in [xp, seven].first { $0.stableID == id } }
        return (s, store, xp, seven)
    }

    func testOpeningWritesNothingAndEachThemeKeepsItsDraft() throws {
        let (s, store, xp, seven) = try session()
        s.choose(xp)
        XCTAssertTrue(s.hasChanges, "a theme that is not on can be applied as it is")
        s.draft.style?.luna = .silver
        s.choose(seven)
        XCTAssertEqual(s.draft.style?.era, .seven)
        s.draft.removed = ["Computer"]
        s.choose(xp)
        XCTAssertEqual(s.draft.style?.luna, .silver)
        XCTAssertEqual(store.writes, [])
        XCTAssertTrue(s.apply())
        XCTAssertEqual(store.writes, ["Windows XP:style", "on:Windows XP"])
        XCTAssertFalse(s.hasChanges)
        XCTAssertTrue(s.hasOpenDrafts, "Windows 7's draft is still open")
        XCTAssertNil(store.themes[seven.stableID])
    }

    func testApplyOnTheActiveThemeDoesNotSwitch() throws {
        let (s, store, xp, _) = try session()
        store.activeThemeID = xp.stableID
        s.choose(xp)
        XCTAssertFalse(s.hasChanges)
        s.draft.source = .finder; s.draft.source = .widgets
        XCTAssertFalse(s.hasChanges, "there and back is no change")
        s.all.bios.quickPOST.toggle(); s.all.pins.append("b")
        s.apply()
        XCTAssertEqual(store.writes, ["all:quickPOST", "all:pins"])
        XCTAssertFalse(s.hasChanges)
    }

    /// What macOS refused stays open and is said; the rest of the same Apply is done.
    func testARefusedDesktopStaysOpen() throws {
        let (s, store, xp, _) = try session()
        store.activeThemeID = xp.stableID; store.refusal = "No."
        s.choose(xp)
        s.draft.source = .finder; s.draft.boot = "os"
        XCTAssertFalse(s.apply(), "the page must not close on it")
        XCTAssertEqual(s.sourceError, "No.")
        XCTAssertEqual(s.draft.source, .finder)
        XCTAssertEqual(s.pending, 1)
        XCTAssertEqual(store.themes[xp.stableID]?.boot, "os")
        s.draft.source = .widgets
        XCTAssertNil(s.sourceError, "taken back")
        s.draft.source = .finder; store.refusal = nil
        XCTAssertTrue(s.apply())
        XCTAssertFalse(s.hasChanges)
    }

    func testDiscardReturnsToTheActiveThemeAndDropsEveryDraft() throws {
        let (s, store, xp, seven) = try session()
        store.activeThemeID = xp.stableID
        s.choose(seven); s.draft.boot = "full"; s.all.bios.setupKey = "F2"
        s.discard()
        XCTAssertEqual(s.theme?.stableID, xp.stableID)
        XCTAssertFalse(s.hasOpenDrafts)
        XCTAssertEqual(s.all.bios.setupKey, "Delete")
        s.choose(seven)
        XCTAssertNil(s.draft.boot)
        XCTAssertEqual(store.writes, [])
    }

    func testOutsideChangesComeInValueByValue() throws {
        let (s, store, xp, _) = try session()
        store.activeThemeID = xp.stableID
        s.choose(xp)
        s.draft.wallpaper = .keep; s.draft.removed = ["A"]
        var now = store.read(xp)
        now.boot = "os"; now.removed = ["B"]; now.wallpaper = .bundled("x.jpg")
        store.themes[xp.stableID] = now
        s.refresh()
        XCTAssertEqual(s.draft.boot, "os", "untouched here: taken over")
        XCTAssertEqual(s.draft.removed, ["A", "B"], "two widgets are two choices")
        XCTAssertEqual(s.draft.wallpaper, .bundled("x.jpg"), "the new value shows")
        XCTAssertTrue(s.conflict("wallpaper"))
        XCTAssertFalse(s.apply(), "to be decided again first")
        XCTAssertEqual(store.writes, [])
        s.draft.wallpaper = .keep
        XCTAssertFalse(s.conflict("wallpaper"))
        XCTAssertTrue(s.apply())
        XCTAssertEqual(store.writes, ["Windows XP:wallpaper,widgets"])
    }

    func testAnotherThemeComingOnNeverGetsTheOldDraft() throws {
        let (s, store, xp, seven) = try session()
        store.activeThemeID = xp.stableID
        s.choose(xp); s.draft.boot = "os"
        store.activeThemeID = seven.stableID   // switched from the menu
        s.refresh()
        XCTAssertEqual(s.theme?.stableID, xp.stableID)
        s.choose(seven)
        XCTAssertNil(s.draft.boot)
        XCTAssertFalse(s.hasChanges)
        s.choose(xp)
        XCTAssertEqual(s.draft.boot, "os")
    }

    /// A folder pinned on the Dock and an app taken off it meanwhile, with an order of its own here.
    func testPinsKeepWhatCameFromTheDock() throws {
        let (s, store, xp, _) = try session()
        store.activeThemeID = xp.stableID; store.all.pins = ["a", "b", "c"]
        s.choose(xp)
        s.all.pins = ["c", "a", "b", "new"]
        store.all.pins = ["a", "c", "__folder__/x"]
        s.refresh()
        XCTAssertEqual(s.all.pins, ["c", "a", "new", "__folder__/x"])
        XCTAssertTrue(s.apply())
        XCTAssertEqual(store.all.pins, ["c", "a", "new", "__folder__/x"])
    }

    /// The mixer, the dock and the options are a draft like the rest, and count one by one.
    func testOptionsAreDraftsAndAreCounted() throws {
        let (s, store, xp, seven) = try session()
        store.activeThemeID = xp.stableID
        s.choose(xp)
        XCTAssertEqual(s.pending, 0)
        s[\.dockMagnification] = false; s.draft.dockPosition = "left"
        XCTAssertEqual(s.pending, 2)
        s[\.dockMagnification] = true
        XCTAssertEqual(s.pending, 1)
        s.on = false
        XCTAssertEqual(s.pending, 2)
        XCTAssertTrue(s.apply())
        XCTAssertEqual(store.writes, ["Windows XP:dockPosition", "off"])
        s.choose(seven)
        XCTAssertNil(s.draft.dockPosition, "another theme keeps its own")
    }

    func testEveryOptionIsThereOnce() {
        XCTAssertEqual(Set(LookOption.all.map(\.id)).count, LookOption.all.count)
        XCTAssertEqual(Set(LookOption.all.map(\.path)).count, LookOption.all.count)
    }

    func testWallpaperRoundTrip() {
        for w in [LookWallpaper.standard, .bundled("a.jpg"), .keep, .own("/p.png")] {
            XCTAssertEqual(LookWallpaper(override: w.stored.override, custom: w.stored.custom), w)
        }
    }

    func testSourceBeforeOneWasChosen() {
        XCTAssertNil(LookSource.derived(themeIcons: true, finderIcons: true), "both at once: the row asks")
        XCTAssertEqual(LookSource.derived(themeIcons: true, finderIcons: false), .widgets)
        XCTAssertEqual(LookSource.derived(themeIcons: false, finderIcons: true), .finder)
        XCTAssertEqual(LookSource.derived(themeIcons: false, finderIcons: false), .widgets)
    }

    func testTheFinderIsLeftAloneWhereItIsRightAndItsOwnStateIsKeptOnce() {
        XCTAssertNil(SystemUIHelper.finderIconsChange(shown: true, now: true, saved: nil))
        let hide = SystemUIHelper.finderIconsChange(shown: false, now: true, saved: nil)
        XCTAssertEqual(hide?.write, false); XCTAssertEqual(hide?.keep, true)
        // Hidden by another program, shown for a Finder desktop: "hidden" is what comes back.
        let show = SystemUIHelper.finderIconsChange(shown: true, now: false, saved: nil)
        XCTAssertEqual(show?.write, true); XCTAssertEqual(show?.keep, false)
        XCTAssertEqual(SystemUIHelper.finderIconsChange(shown: true, now: false, saved: true)?.keep, true, "the first state found stays")
    }

    func testTheSharedLayoutKeepsPlacesAndHidesOneIcon() throws {
        let xp = try theme("WindowsXP"), entries = DesktopIconsController.entries(for: xp)
        let grid = DesktopIconsController.Grid(xp.config, scale: 1), area = NSRect(x: 0, y: 30, width: 1470, height: 900)
        var custom = DesktopStore.ThemeCustom(); custom.printer = false   // the theme's own icons only
        custom.positions[entries[0].name] = [700, 400]
        let all = DesktopIconsController.layout(entries, custom: custom, config: xp.config, grid: grid, area: area)
        XCTAssertEqual(all.count, entries.count)
        XCTAssertEqual(all[0].frame.origin, NSPoint(x: 700, y: 400))
        custom.removed = [entries[1].name]
        let fewer = DesktopIconsController.layout(entries, custom: custom, config: xp.config, grid: grid, area: area)
        XCTAssertEqual(fewer.map(\.entry.name), entries.map(\.name).filter { $0 != entries[1].name })
        for f in fewer { XCTAssertTrue(area.insetBy(dx: -1, dy: -1).contains(f.frame), f.entry.name) }
    }
}
