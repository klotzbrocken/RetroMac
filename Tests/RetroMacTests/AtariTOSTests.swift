import XCTest
@testable import RetroMac

/// Atari TOS 4.04 (Lastenheft „Atari TOS 4.04 für RetroMac“ and its „Überarbeitung“): the manifest,
/// the GEM geometry, the labels, the desktop's layout, the APPS catalogue and its sorting.
final class AtariTOSTests: XCTestCase {
    private let bundle = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Resources/Themes/AtariTOS404.retromactheme")

    func testManifestAndEveryIconItNames() throws {
        let theme = try ThemeBundle(url: bundle, isBuiltIn: true)
        let c = theme.config
        XCTAssertEqual(c.id, "com.retromac.atari.tos404")
        XCTAssertEqual(ThemeManager.category(of: theme), "Unix, Amiga & Atari", "listed with the other non-Apple, non-Windows desktops")
        XCTAssertEqual(c.chrome?.style, "gem")
        XCTAssertEqual(RetroFrameTheme.legacyKeyFromName(c.name), "gem", "an imported copy without chrome.style keeps GEM")
        XCTAssertNotNil(SwitcherCapability.matrix[c.id ?? ""])
        for file in Set(c.iconMappings.values) + [c.fallbackIcon ?? "?", "drive.png", "trash-empty.png", "trash-full.png", "folder.png"] {
            XCTAssertNotNil(theme.iconResource(file), file)
            XCTAssertNotNil(theme.iconResource(file.replacingOccurrences(of: ".png", with: "_sel.png")), "\(file) has no selected state")
        }
    }

    /// `_2.png`: " Desk " covers 16 … 63, the titles follow each other a space either side.
    func testMenuBarTitlesSitWhereGEMPutThem() {
        XCTAssertEqual(GEMMenuBarView.titleRect(0), NSRect(x: 16, y: 0, width: 48, height: 18))
        XCTAssertEqual(GEMMenuBarView.titleRect(1).minX, 64)
        XCTAssertEqual(GEMMenuBarView.titleRect(3), NSRect(x: 160, y: 0, width: 72, height: 18))
    }

    /// `_3.png`: 16-unit rows in a one-unit line, as wide as the longest entry and five cells more
    /// (drawn at two points a unit); the View menu in the Falcon's order.
    func testPulldownSizeAndTheViewMenu() throws {
        let items = GEMMenus.items("View")
        XCTAssertEqual(items.map(\.title).filter { !$0.isEmpty },
                       ["Show as Icons", "Show as Text", "Sort by Name", "Sort by Date", "Sort by Size", "Sort by Type", "No sort", "Size to Fit", "Set Color & Style..."])
        let rep = try XCTUnwrap(PlatinumMenuController.shared.snapshot(items, look: .gem))
        XCTAssertEqual(rep.size.width, CGFloat("Set Color & Style...".count + 5) * 8 + 2, "in units")
        XCTAssertEqual(rep.size.height, CGFloat(items.count) * 16 + 2)
    }

    /// The 8 × 8 labels: case kept, broken at spaces, two lines at most, an ellipsis after that;
    /// the running mark keeps room on an app's first line.
    func testLabelsWrapAtWords() {
        XCTAssertEqual(GEMChrome.wrap("Microsoft PowerPoint", first: 10), ["Microsoft", "PowerPoint"])
        XCTAssertEqual(GEMChrome.wrap("ChatGPT"), ["ChatGPT"])
        XCTAssertEqual(GEMChrome.wrap("Macintosh HD"), ["Macintosh", "HD"])
        XCTAssertEqual(GEMChrome.wrap("Adobe Photoshop Lightroom Classic"), ["Adobe", "Photoshop…"])
        XCTAssertEqual(GEMChrome.wrap("Supercalifragilistic"), ["Supercalifr", "agilistic"], "a word longer than a line breaks")
        let a = GEMChrome.wrap("Microsoft Word"), b = GEMChrome.wrap("Microsoft Wordpad Pro Edition")
        XCTAssertNotEqual(a, b, "two names starting alike stay apart")
        let l = GEMChrome.iconLayout(cell: NSRect(x: 0, y: 0, width: 92, height: 55), name: "Microsoft PowerPoint", isApp: true)
        XCTAssertEqual(l.icon, NSRect(x: 30, y: 0, width: 32, height: 32))
        XCTAssertEqual(l.lines.map(\.box.height), [10, 10])
        XCTAssertEqual(l.lines[1].box.width, 10 * 8 + 4, "PowerPoint on its own line, two units either side")
        XCTAssertTrue(l.contains(NSPoint(x: l.lines[1].box.maxX - 1, y: l.lines[1].box.midY)), "the end of the second line selects the app")
        XCTAssertTrue(l.lines.allSatisfy { $0.box.minX >= 0 && $0.box.maxX <= 92 }, "inside the APPS cell")
    }

    /// Umlauts come from the ST's code page; a character it lacks comes from a Mac font.
    func testTheSTCodePage() {
        XCTAssertEqual(GEMFont.code("A"), 0x41)
        XCTAssertEqual(GEMFont.code("ü"), 0x81); XCTAssertEqual(GEMFont.code("Ä"), 0x8E); XCTAssertEqual(GEMFont.code("ß"), 0x9E)
        XCTAssertNil(GEMFont.code("写"))
        XCTAssertEqual(GEMFont.system.glyphs.count, 256 * 16); XCTAssertEqual(GEMFont.label.glyphs.count, 256 * 8)
        XCTAssertEqual(GEMFont.label.glyphs[Int(Character("I").asciiValue!) * 8 + 1] != 0, true, "the glyphs are there")
        for ch in "C D E" where ch != " " { XCTAssertNotNil(GEMChrome.small[ch], "drive letters keep the small font") }
    }

    /// SYSTEM and APPS down the left from the top, TRASH in the bottom left corner, pinned apps
    /// down the right; a saved cell wins when it is on screen and free.
    func testDesktopLayout() {
        let ids = ["boot", "apps", "vol:/Volumes/X", "trash", "app:/Applications/A.app"]
        let fresh = GEMDesktopView.layout(ids, saved: [:], columns: 10, rows: 8).cells
        XCTAssertTrue(fresh["boot"]! == (0, 0)); XCTAssertTrue(fresh["apps"]! == (0, 1)); XCTAssertTrue(fresh["vol:/Volumes/X"]! == (0, 2))
        XCTAssertTrue(fresh["trash"]! == (0, 7)); XCTAssertTrue(fresh["app:/Applications/A.app"]! == (9, 0))
        let moved = GEMDesktopView.layout(ids, saved: ["apps": [4, 3], "trash": [40, 2], "boot": [4, 3]], columns: 10, rows: 8).cells
        XCTAssertTrue(moved["boot"]! == (4, 3), "saved and free")
        XCTAssertTrue(moved["apps"]! == (0, 0), "its saved cell taken: the next free one")
        XCTAssertTrue(moved["trash"]! == (0, 7), "off screen: back to its corner")
    }

    /// Five objects on four cells: no icon covers another, SYSTEM, APPS and TRASH keep theirs,
    /// the last pins wait behind a More icon (P1).
    func testFullDesktopOverflowsIntoMore() {
        let ids = ["boot", "apps", "trash", "app:/A.app", "app:/B.app", "app:/C.app"]
        let l = GEMDesktopView.layout(ids, saved: ["app:/A.app": [0, 0]], columns: 2, rows: 2)
        XCTAssertNotNil(l.cells["boot"]); XCTAssertNotNil(l.cells["apps"]); XCTAssertNotNil(l.cells["trash"]); XCTAssertNotNil(l.cells["more"])
        let used = l.cells.values.map { $0.c * 100 + $0.r }
        XCTAssertEqual(Set(used).count, used.count, "one icon per cell")
        XCTAssertEqual(l.overflow, ["app:/A.app", "app:/B.app", "app:/C.app"])
        XCTAssertTrue(GEMDesktopView.layout(ids, saved: [:], columns: 4, rows: 4).overflow.isEmpty)
    }

    /// Five objects on four cells without a pin to give way: a volume goes behind More, so
    /// SYSTEM, APPS and TRASH keep their cells and both volumes stay reachable (P1).
    func testFullDesktopWithoutPinsKeepsEveryVolumeReachable() {
        let ids = ["boot", "apps", "vol:/Volumes/A", "vol:/Volumes/B", "trash"]
        let l = GEMDesktopView.layout(ids, saved: [:], columns: 2, rows: 2)
        for id in ["boot", "apps", "trash", "more"] { XCTAssertNotNil(l.cells[id], id) }
        XCTAssertEqual(l.cells.count, 4)
        let used = l.cells.values.map { $0.c * 100 + $0.r }
        XCTAssertEqual(Set(used).count, used.count, "one icon per cell")
        for id in ids { XCTAssertTrue(l.cells[id] != nil || l.overflow.contains(id), "\(id) reachable") }
        XCTAssertEqual(l.overflow, ["vol:/Volumes/A", "vol:/Volumes/B"])
        // Saved cells of the volumes do not push SYSTEM or APPS off the desktop.
        let saved = GEMDesktopView.layout(ids, saved: ["vol:/Volumes/A": [0, 0], "vol:/Volumes/B": [1, 0]], columns: 2, rows: 2)
        for id in ["boot", "apps", "trash", "more"] { XCTAssertNotNil(saved.cells[id], id) }
    }

    /// Drive A keeps its cell like SYSTEM, APPS and TRASH; volumes give way to it.
    func testFloppyKeepsItsCell() {
        let ids = ["floppy", "boot", "apps", "vol:/Volumes/A", "vol:/Volumes/B", "vol:/Volumes/C", "trash"]
        let l = GEMDesktopView.layout(ids, saved: [:], columns: 3, rows: 2)
        for id in ["floppy", "boot", "apps", "trash", "more"] { XCTAssertNotNil(l.cells[id], id) }
        XCTAssertTrue(l.cells["floppy"]! == (0, 0), "A first, top left, as on the Falcon")
        for id in ids { XCTAssertTrue(l.cells[id] != nil || l.overflow.contains(id), "\(id) reachable") }
    }

    /// A pin on an ejected disk stays, and its place with it; one deleted from a disk that is here goes (P2b).
    func testPinOnAnAbsentDiskKeepsItsPlace() {
        XCTAssertTrue(GEMDesktopView.onAbsentVolume("/Volumes/NotHere-\(UUID().uuidString)/Tool.app"))
        XCTAssertFalse(GEMDesktopView.onAbsentVolume("/Applications/Gone-\(UUID().uuidString).app"))
        XCTAssertFalse(GEMDesktopView.onAbsentVolume("/Volumes"))
        let stored: [String: [CGFloat]] = ["app:/Volumes/X/Tool.app": [7, 2], "boot": [0, 0]]
        let after = GEMDesktopView.storing(["boot": (0, 1), "more": (9, 9)], in: stored, display: nil)
        XCTAssertEqual(after["app:/Volumes/X/Tool.app"], [7, 2], "kept while its disk is away")
        XCTAssertEqual(after["boot"], [0, 1]); XCTAssertNil(after["more"])
    }

    /// Each other screen keeps its own APPS place by display UUID; the main desktop's stay apart (P2a).
    func testEachScreenKeepsItsAppsPlace() {
        var stored: [String: [CGFloat]] = ["apps": [0, 1]]
        stored = GEMDesktopView.storing(["apps": (3, 2)], in: stored, display: "UUID-B")
        XCTAssertEqual(GEMDesktopView.positions(stored, display: nil), ["apps": [0, 1]])
        XCTAssertEqual(GEMDesktopView.positions(stored, display: "UUID-B"), ["apps": [3, 2]])
        XCTAssertEqual(GEMDesktopView.positions(stored, display: "UUID-C"), [:])
        let l = GEMDesktopView.layout(["apps"], saved: GEMDesktopView.positions(stored, display: "UUID-B"), columns: 8, rows: 6)
        XCTAssertTrue(l.cells["apps"]! == (3, 2)); XCTAssertTrue(l.overflow.isEmpty)
        XCTAssertTrue(GEMDesktopView.layout(["apps"], saved: [:], columns: 8, rows: 6).cells["apps"]! == (0, 0), "a new screen: top left")
    }

    /// The screens make one desktop: a click on one screen's desk clears the others' selection,
    /// and the File menu acts on the desk that holds one.
    func testSelectionIsOnOneScreenAtATime() {
        let main = GEMDesktopView(frame: NSRect(x: 0, y: 0, width: 640, height: 400))
        let second = GEMDesktopView(frame: NSRect(x: 0, y: 0, width: 640, height: 400))
        second.displayID = "UUID-B"
        XCTAssertNil(GEMDesktopController.selectedDesk(in: [main, second]))
        main.selection = ["apps"]
        XCTAssertTrue(GEMDesktopController.selectedDesk(in: [main, second]) === main)
        GEMDesktopController.deselect([main, second], except: second)
        second.selection = ["app:/Applications/A.app"]
        XCTAssertTrue(main.selection.isEmpty, "selecting on the second screen deselects the main one")
        XCTAssertTrue(GEMDesktopController.selectedDesk(in: [main, second]) === second)
        GEMDesktopController.deselect([main, second], except: main)
        XCTAssertNil(GEMDesktopController.selectedDesk(in: [main, second]), "a click on the main desk's background clears it")
    }

    /// An app dropped on another screen's desk is pinned there by display UUID, with its place;
    /// it survives saving, shows dimmed while its disk is away, and goes from that screen alone.
    func testPinsLiveOnTheirScreen() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("gempins-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        let tool = root.appendingPathComponent("Tool.app"), away = URL(fileURLWithPath: "/Volumes/NotHere-\(UUID().uuidString)/Away.app")
        try fm.createDirectory(at: tool, withIntermediateDirectories: true)
        var custom = DesktopStore.ThemeCustom()
        GEMDesktopView.pinning([tool, away, root.appendingPathComponent("notes.txt")], display: "UUID-B", at: (3, 2), in: &custom)
        GEMDesktopView.pinning([tool], display: "UUID-B", at: nil, in: &custom)
        GEMDesktopView.pinning([tool], display: nil, at: nil, in: &custom)
        XCTAssertEqual(custom.added.count, 3, "once per screen, documents not pinned")

        let reloaded = try JSONDecoder().decode(DesktopStore.ThemeCustom.self, from: JSONEncoder().encode(custom))
        let onB = GEMDesktopView.pins(reloaded.added, display: "UUID-B")
        XCTAssertEqual(onB.map(\.id), ["app:" + tool.path, "app:" + away.path])
        XCTAssertEqual(onB.map(\.missing), [false, true], "not reachable while its disk is away")
        XCTAssertEqual(GEMDesktopView.pins(reloaded.added, display: nil).map(\.id), ["app:" + tool.path])
        XCTAssertTrue(GEMDesktopView.pins(reloaded.added, display: "UUID-C").isEmpty)

        let placesB = GEMDesktopView.positions(reloaded.positions, display: "UUID-B")
        XCTAssertEqual(placesB["app:" + tool.path], [3, 2])
        let l = GEMDesktopView.layout(["apps"] + onB.map(\.id), saved: placesB, columns: 8, rows: 6)
        XCTAssertTrue(l.cells["app:" + tool.path]! == (3, 2)); XCTAssertTrue(l.cells["apps"]! == (0, 0))
        let main = GEMDesktopView.layout(["apps", "app:" + tool.path], saved: GEMDesktopView.positions(reloaded.positions, display: nil), columns: 8, rows: 6)
        XCTAssertTrue(main.cells["app:" + tool.path]! == (7, 0), "the main desk's pin of the same app keeps its own place")

        var removed = reloaded
        GEMDesktopView.unpinning([tool.path], display: "UUID-B", in: &removed)
        XCTAssertEqual(GEMDesktopView.pins(removed.added, display: "UUID-B").map(\.id), ["app:" + away.path])
        XCTAssertEqual(GEMDesktopView.pins(removed.added, display: nil).map(\.id), ["app:" + tool.path], "the main screen's pin stays")
        XCTAssertNil(removed.positions["app:\(tool.path)@UUID-B"])
    }

    /// Apps in vendor folders however they nest (to the scan's depth), none inside a package, a
    /// link and an installed copy once; a located folder joins; namesakes say where they are.
    func testAppsScanFindsEachAppOnce() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("gemapps-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        for p in ["A.app", "Vendor/B.app", "Vendor/Deep/C.app", "Vendor/Deep/Deeper/Deepest/D.app", "A.app/Contents/Helpers/H.app",
                  "Elsewhere/E.app", "Other/A.app"] {
            try fm.createDirectory(at: root.appendingPathComponent(p), withIntermediateDirectories: true)
        }
        try fm.createSymbolicLink(at: root.appendingPathComponent("Link.app"), withDestinationURL: root.appendingPathComponent("A.app"))
        try fm.createSymbolicLink(at: root.appendingPathComponent("Vendor/Loop"), withDestinationURL: root)
        let found = GEMApps.scan(roots: [root], extra: [root.appendingPathComponent("Elsewhere"), URL(fileURLWithPath: "/nowhere/Z.app")])
        XCTAssertEqual(found.map { $0.url.lastPathComponent }.sorted(), ["A.app", "A.app", "B.app", "C.app", "E.app"])
        XCTAssertEqual(Set(found.filter { $0.name == "A" }.map(\.label)), ["A (\(root.lastPathComponent))", "A (Other)"])
    }

    /// Sorting keeps the app, whatever the order: by name, newest first, largest first, by type, unsorted.
    func testSortModes() {
        let old = Date(timeIntervalSince1970: 0), new = Date()
        let a = GEMApp(url: URL(fileURLWithPath: "/A.app"), name: "Alpha", bundleID: nil, category: "games", date: old)
        let b = GEMApp(url: URL(fileURLWithPath: "/B.app"), name: "beta", bundleID: nil, category: "", date: new)
        let c = GEMApp(url: URL(fileURLWithPath: "/C.app"), name: "Gamma", bundleID: nil, category: "business", date: nil)
        let list = [b, c, a]
        XCTAssertEqual(GEMApps.sorted(list, by: .name).map(\.name), ["Alpha", "beta", "Gamma"])
        XCTAssertEqual(GEMApps.sorted(list, by: .date).map(\.name), ["beta", "Alpha", "Gamma"])
        XCTAssertEqual(GEMApps.sorted(list, by: .size, sizes: ["/C.app": 9, "/A.app": 5]).map(\.name), ["Gamma", "Alpha", "beta"])
        XCTAssertEqual(GEMApps.sorted(list, by: .type).map(\.name), ["Gamma", "Alpha", "beta"], "undeclared last")
        XCTAssertEqual(GEMApps.sorted(list, by: .none).map(\.name), ["beta", "Gamma", "Alpha"])
    }

    /// A located place whose disk is away keeps its apps, marked; back, a deleted one is forgotten.
    func testLocatedAppsOnADiskThatIsAway() throws {
        let away = "/Volumes/NotHere-\(UUID().uuidString)"
        let r = GEMApps.catalogue(located: [away], remembered: [away + "/Tool.app", "/elsewhere/Other.app"])
        let tool = try XCTUnwrap(r.apps.first { $0.url.path == away + "/Tool.app" })
        XCTAssertTrue(tool.missing); XCTAssertEqual(tool.name, "Tool")
        XCTAssertFalse(r.apps.contains { $0.url.path == "/elsewhere/Other.app" }, "not under a located place")
        XCTAssertEqual(r.remember, [away + "/Tool.app"])
    }

    /// The Desk menu lists the running programs after a rule, RetroMac itself left out.
    func testDeskMenuListsTheRunningPrograms() {
        let titles = GEMMenus.items("Desk").map(\.title)
        XCTAssertEqual(Array(titles.prefix(3)).filter { !$0.isEmpty }, ["Desktop Info...", "RetroMac Applications..."])
        let listed = GEMRunning.shared.recent()
        XCTAssertFalse(listed.contains { $0.processIdentifier == getpid() })
        XCTAssertEqual(titles.count, listed.isEmpty ? 3 : 4 + listed.count)
        XCTAssertTrue(titles.dropFirst(4).allSatisfy { $0.hasPrefix("  ") }, "indented as GEM listed its accessories")
    }

    /// GEM's bars over the windows: the APPS window's 20-unit row at either desktop resolution.
    func testGEMTitleBarsAndTheDesktopResolution() {
        XCTAssertEqual(TitleBarOverlayController.style(for: "gem"), .gem)
        XCTAssertEqual(GEMChrome.scale(for: "original"), 2); XCTAssertEqual(GEMChrome.scale(for: "half"), 1); XCTAssertEqual(GEMChrome.scale(for: nil), 2)
        let before = GEMChrome.scale
        defer { GEMChrome.scale = before }
        GEMChrome.scale = 2; XCTAssertEqual(TitleBarOverlayController.stripHeight(.gem), 40)
        GEMChrome.scale = 1; XCTAssertEqual(TitleBarOverlayController.stripHeight(.gem), 20)
        let v = GEMView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        XCTAssertEqual(v.bounds.size, NSSize(width: 400, height: 200), "one unit a point at 50%")
    }
}

