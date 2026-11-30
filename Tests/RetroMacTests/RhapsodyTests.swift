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
        XCTAssertEqual(normal.count, 40)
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
        XCTAssertEqual(RhapsodyMenus.items("View").map(\.title), ["Icons"])
        XCTAssertEqual(RhapsodyMenus.items("Tools").map(\.title), ["Processes"])
        XCTAssertEqual(RhapsodyMenus.items("Services").map(\.dimmed), [true])
    }
}
