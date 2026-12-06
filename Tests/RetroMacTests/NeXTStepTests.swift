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

    func testAppsOfOneNameSayWhereTheyAre() {
        let apps = [AllPrograms.App(name: "Tool", bundleID: "a", folder: nil, path: "/Applications/Tool.app"),
                    AllPrograms.App(name: "Tool", bundleID: "b", folder: nil, path: NSHomeDirectory() + "/Applications/Tool.app"),
                    AllPrograms.App(name: "Mail", bundleID: "c", folder: nil, path: "/System/Applications/Mail.app")]
        XCTAssertEqual(NextFileViewerView.labels(apps), ["Tool (Applications)", "Tool (~/Applications)", "Mail"])
    }

    func testTheFileViewerOpensRealFoldersAndMakesNewOnes() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nx44-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("Sources"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let viewer = NextFileViewerView(frame: NSRect(x: 0, y: 0, width: 448, height: 498))
        viewer.open(dir)
        XCTAssertEqual(viewer.place, .folder(dir))
        XCTAssertTrue(viewer.newFolder())
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("New Folder").path))
        viewer.open(dir.appendingPathComponent("Missing"))
        XCTAssertEqual(viewer.place, .folder(dir), "a folder that cannot be read leaves the viewer where it was")
    }

    func testTheGridLinesUpWithTheDock() {
        let screen = NSRect(x: 0, y: 0, width: 1280, height: 800)
        let area = NextWorkspaceGrid.area(screen)
        let corner = NextWorkspaceGrid.snap(NSPoint(x: 5000, y: -50), in: area)
        XCTAssertEqual(corner.x, 1280 - NextDockView.width - 64, "the last column 2 points beside the Dock's tiles")
        XCTAssertEqual(corner.y, 4, "the bottom row level with the Recycler")
        XCTAssertEqual(NextWorkspaceGrid.freeCells(count: 1, in: area, fromRight: true, taken: []).first, corner)
        XCTAssertEqual(NextWorkspaceGrid.snap(NSPoint(x: -40, y: 5000), in: area), NSPoint(x: 0, y: 800 - 4 - 64),
                       "the first column at the left edge, the top row level with the Workspace tile")
    }

    /// Änderung 44: windows cover loose icons and miniwindows, the Dock stands in front of windows,
    /// the main menu in front of the Dock, an open submenu and an alert in front of all of them.
    func testTheWindowOrderIsNeXTs() {
        XCTAssertGreaterThan(NextTier.icons, .init(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow))))
        XCTAssertLessThan(NextTier.icons, .normal)
        XCTAssertGreaterThan(NextTier.dock, .normal)
        XCTAssertGreaterThan(NextTier.mainMenu, NextTier.dock)
        XCTAssertGreaterThan(NextTier.trackedMenu, NextTier.mainMenu)
        XCTAssertGreaterThan(NSWindow.Level.modalPanel, NextTier.trackedMenu)
        let dock = NextDockController.shared
        let was = dock.lowered
        dock.toggleLowered(); XCTAssertNotEqual(dock.lowered, was)
        dock.toggleLowered(); XCTAssertEqual(dock.lowered, was)
    }
}
