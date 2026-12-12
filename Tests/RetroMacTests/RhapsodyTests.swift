import XCTest
@testable import RetroMac

/// Apple Rhapsody DR2 (Lastenheft „Rhapsody DR2“): Mac OS 9's Platinum chrome with NeXT's
/// Workspace Manager desktop — the manifest, its pictures, the desktop pattern and the bar.
final class RhapsodyTests: XCTestCase {
    private let bundle = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Resources/Themes/RhapsodyDR2.retromactheme")

    func testManifestAndEveryIconItNames() throws {
        let theme = try ThemeBundle(url: bundle, isBuiltIn: true)
        let c = theme.config
        XCTAssertEqual(c.id, "com.retromac.apple.rhapsody-dr2")
        XCTAssertEqual(c.chrome?.style, "macos9", "Platinum windows and the Application menu")
        XCTAssertEqual(RetroFrameTheme.legacyKeyFromName(c.name), "macos9")
        XCTAssertEqual(c.dock.dockStyle, "none", "DR2 had no Dock")
        XCTAssertNotNil(SwitcherCapability.matrix[c.id ?? ""])
        // The right column: the start-up disk and any other, home and Applications on top, three launchers round the middle, the Trash below.
        let icons = try XCTUnwrap(c.desktopIcons)
        XCTAssertEqual(icons.map(\.type), ["folder", "volumes", "folder", "appfolder", "app", "app", "app", "trash"])
        XCTAssertEqual(icons.filter { $0.anchor == "middle" }.map(\.name), ["MailViewer.app", "TextEdit.app", "Preferences.app"])
        XCTAssertEqual(icons.last?.gridY, -1)
        for f in Set(c.iconMappings.values) + icons.map(\.icon) + [c.fallbackIcon ?? "?"] { XCTAssertNotNil(theme.iconResource(f), f) }
    }

    /// Every motif has its selected state: the grey plate, 66 × 52, around the 48 × 48 picture.
    func testSelectedPicturesAreTheGreyPlate() throws {
        let dir = bundle.appendingPathComponent("icons")
        let normal = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .filter { $0.hasSuffix(".png") && !$0.hasSuffix("-sel.png") && $0 != "workspace.png" }
        XCTAssertEqual(normal.count, 56)   // with the Retro-Printer (document 60)
        for f in normal {
            let sel = try XCTUnwrap(NSImageRep(contentsOf: dir.appendingPathComponent((f as NSString).deletingPathExtension + "-sel.png")), f)
            XCTAssertEqual([sel.pixelsWide, sel.pixelsHigh], [66, 52], f)
        }
    }

    /// The desktop is a 4 × 4 tile of #666699 and #6666AA, and the bar flat #DDDDDD over a black rule.
    func testPatternAndMenuBar() throws {
        let tile = try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: bundle.appendingPathComponent("tile-dr2.png"))))
        XCTAssertEqual([tile.pixelsWide, tile.pixelsHigh], [4, 4])
        var seen = Set<String>(), px = [Int](repeating: 0, count: 4)
        for y in 0..<4 { for x in 0..<4 { tile.getPixel(&px, atX: x, y: y); seen.insert(String(format: "%02X%02X%02X", px[0], px[1], px[2])) } }
        XCTAssertEqual(seen, ["666699", "6666AA"])
        let cfg = try ThemeBundle(url: bundle, isBuiltIn: true).config
        let bar = try XCTUnwrap(ThemeManager.menuBarStyle(for: cfg))
        XCTAssertEqual(bar.cacheTag.prefix(18), "DDDDDDDDDDDD000000")
    }

    /// The Workspace's bar: DR2's seven titles in its order, laid out left to right after the apple,
    /// and menus that only offer what works (Edit greyed, View with its one view, Services empty).
    func testWorkspaceMenuBar() {
        XCTAssertEqual(RhapsodyMenus.titles, ["File", "Edit", "View", "Tools", "Window", "Services", "Help"])
        let v = RhapsodyMenuBarView(frame: NSRect(x: 0, y: 0, width: 1470, height: 24))
        let rects = RhapsodyMenus.titles.indices.map(v.titleRect)
        XCTAssertGreaterThan(rects[0].minX, 20, "the apple comes first")
        for (a, b) in zip(rects, rects.dropFirst()) { XCTAssertEqual(a.maxX, b.minX, accuracy: 0.5) }
        XCTAssertLessThan(rects.last!.maxX, v.appMenuRect.minX, "the application menu stays at the right end")
        XCTAssertTrue(RhapsodyMenus.items("Edit").allSatisfy { $0.dimmed || $0.title.isEmpty })
        XCTAssertEqual(RhapsodyMenus.items("View").map(\.title), ["Icons", "Columns", "", "Shelf"])
        XCTAssertEqual(RhapsodyMenus.items("Tools").map(\.title), ["Processes"])
        XCTAssertEqual(RhapsodyMenus.items("Services").map(\.dimmed), [true])
    }

    /// ⌘O and ⌘W: shown at the right of File's rows, and the keys run those rows.
    func testKeyEquivalents() {
        let file = RhapsodyMenus.items("File")
        XCTAssertEqual(file.first { $0.title == "Open" }?.shortcut, "⌘O")
        XCTAssertEqual(file.first { $0.title == "Close Window" }?.shortcut, "⌘W")
        XCTAssertEqual(RhapsodyMenus.row(forKey: "o")?.title, "Open")
        XCTAssertEqual(RhapsodyMenus.row(forKey: "w")?.title, "Close Window")
        XCTAssertEqual(RhapsodyMenus.row(forKey: "m")?.title, "Miniaturize Window")
        XCTAssertNil(RhapsodyMenus.row(forKey: "q"), "no key the menus do not show")
    }

    /// A click on the desktop holds the Workspace's bar while the app then in front, RetroMac or the
    /// Finder (with its windows still up) is in front; another app coming forward ends it.
    func testDesktopClickHoldsTheWorkspace() {
        func holds(_ held: pid_t?, _ front: pid_t?, finder: Bool = false) -> Bool {
            RhapsodyMenuBarController.holdsWorkspace(heldFor: held, front: front, own: 1, frontIsFinder: finder)
        }
        XCTAssertFalse(holds(nil, 7), "no desktop click: the front app decides")
        XCTAssertTrue(holds(7, 7))
        XCTAssertTrue(holds(7, 9, finder: true), "the click on the free desktop brought the Finder forward")
        XCTAssertTrue(holds(7, 1))
        XCTAssertTrue(holds(7, nil))
        XCTAssertFalse(holds(7, 9), "another app came to the front")
    }

    /// A Workspace menu let go clear of the bar and 16 pt clear of the menu tears off; on the bar or near the menu it does not.
    func testTearOffNeedsToLeaveTheMenu() {
        let bar = NSRect(x: 0, y: 876, width: 1470, height: 24), menu = NSRect(x: 40, y: 780, width: 160, height: 96)
        XCTAssertTrue(RhapsodyMenus.tearsOff(at: NSPoint(x: 120, y: 700), menu: menu, bar: bar))
        XCTAssertTrue(RhapsodyMenus.tearsOff(at: NSPoint(x: 260, y: 820), menu: menu, bar: bar))
        XCTAssertFalse(RhapsodyMenus.tearsOff(at: NSPoint(x: 120, y: 770), menu: menu, bar: bar), "just below the menu")
        XCTAssertFalse(RhapsodyMenus.tearsOff(at: NSPoint(x: 60, y: 880), menu: menu, bar: bar), "back on the bar")
        XCTAssertFalse(RhapsodyMenus.tearsOff(at: NSPoint(x: 90, y: 800), menu: menu, bar: bar), "over the menu")
    }

    /// Rows about 80 pt apart (DR2's are 75) with room for a two-line name: the plate's two 13 pt
    /// lines under the 48 pt icon and its 2 pt top margin fit the cell.
    func testRowPitchFitsTwoLineNames() throws {
        let c = try ThemeBundle(url: bundle, isBuiltIn: true).config
        let cell = try XCTUnwrap(c.desktopCellHeight), label = try XCTUnwrap(c.desktopLabel)
        XCTAssertEqual(cell, 80)
        let twoLines = 2 + 48 + (label.gap ?? 0) + 2 * (label.lineHeight ?? 99) + 2
        XCTAssertLessThanOrEqual(twoLines, cell)
    }
}
