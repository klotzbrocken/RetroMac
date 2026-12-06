import XCTest
@testable import RetroMac

/// NeXTSTEP 3.3 (Audit 42).
final class NeXTStepTests: XCTestCase {
    func testTheUsersShortcutsShowOnADesktopWithoutThemeIcons() {
        // P1: NeXT's manifest has no desktop icons; a Game Library shortcut must still appear.
        typealias E = DockThemeConfig.DesktopIconEntry
        var saved = DesktopStore.ThemeCustom()
        XCTAssertFalse(DesktopIconsController.hasIcons(entries: [], saved: saved))
        saved.added = [E(name: "Doom", icon: "", type: "doom")]
        XCTAssertTrue(DesktopIconsController.hasIcons(entries: [], saved: saved))
        saved.removed = ["Doom"]
        XCTAssertFalse(DesktopIconsController.hasIcons(entries: [], saved: saved), "one taken away again")
    }

    func testAppIconsAndMiniwindowsNeverShareACell() {
        // P2: twelve of each at 1280 points; the bottom row fills from both ends, then wraps.
        let area = NextWorkspaceGrid.area(NSRect(x: 0, y: 0, width: 1280, height: 775))
        let apps = NextWorkspaceGrid.freeCells(count: 12, in: area, fromRight: false, taken: [])
        let appRects = apps.map { NSRect(origin: $0, size: NSSize(width: 64, height: 64)) }
        let minis = NextWorkspaceGrid.freeCells(count: 12, in: area, fromRight: true, taken: appRects)
        XCTAssertEqual(minis.count, 12)
        let all = appRects + minis.map { NSRect(origin: $0, size: NSSize(width: 64, height: 64)) }
        for (i, a) in all.enumerated() {
            XCTAssertTrue(area.contains(a), "every tile left of the Dock, on screen")
            for b in all[(i + 1)...] { XCTAssertFalse(a.intersects(b)) }
        }
        XCTAssertTrue(minis.contains { $0.y > area.minY }, "the row that is full wraps upwards")
    }

    func testASavedPlaceOnAMonitorThatIsGoneComesBack() {
        let main = NSRect(x: 0, y: 0, width: 1280, height: 775)
        let area = NextWorkspaceGrid.area(main)
        let onSecond = NSPoint(x: 1500, y: 100)
        XCTAssertEqual(NextWorkspaceGrid.visible(onSecond, in: area, screens: [main, NSRect(x: 1280, y: 0, width: 1920, height: 1050)]), onSecond)
        let back = NextWorkspaceGrid.visible(onSecond, in: area, screens: [main])
        XCTAssertTrue(area.contains(NSRect(origin: back, size: NSSize(width: 64, height: 64))))
        XCTAssertEqual(back.y, 100, "only as far as needed")
    }

    func testDockedAppsGetNoLooseIcon() {
        XCTAssertTrue(NextDockView.dockedApps.contains("com.apple.mail"))
    }

    func testNeXTSTEPHidesTheMacMenuBar() throws {
        // NeXT had its own Workspace menu at the top left, no bar across the screen.
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources/Themes/NeXTSTEP.retromactheme")
        XCTAssertEqual(try ThemeBundle(url: url, isBuiltIn: true).config.hideMenuBarDefault, true)
    }

    func testTodaysAppsGetLastenheft44sMotifs() throws {
        // The 15 drawings sit inset on NeXT's silver tile, so only the free motifs ship.
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources/Themes/NeXTSTEP.retromactheme")
        let theme = try ThemeBundle(url: url, isBuiltIn: true)
        for bid in ["com.anthropic.claudefordesktop", "com.google.Chrome", "com.microsoft.Word", "com.apple.iWork.Pages", "com.apple.MobileSMS"] {
            let file = try XCTUnwrap(theme.iconURL(for: bid), bid)
            XCTAssertEqual(NSImage(contentsOf: file)?.size, NSSize(width: 64, height: 64), bid)
        }
    }
}
