import XCTest
@testable import RetroMac

/// Rearranging the dock: the slot a drop names counts the icons of the group without the
/// dragged one, so a move to the right lands where it was let go and not one further on.
final class DockReorderTests: XCTestCase {

    private func app(_ id: String) -> DockApp { DockApp(bundleID: id, customIconPath: nil, order: 0) }
    private func folder(_ path: String) -> DockApp {
        DockApp(bundleID: "__folder__" + path, customIconPath: nil, order: 0, folderPath: path)
    }
    private func ids(_ apps: [DockApp]) -> [String] { apps.map(\.bundleID) }
    private let everything: (DockApp) -> Bool = { _ in true }

    func testMovingRightLandsBetweenTheIconsItWasDroppedBetween() {
        // A B C D, B dropped between C and D: without B the row is A C D, and C is before the
        // drop point, A too — slot 2.
        let r = AppManager.reordered([app("A"), app("B"), app("C"), app("D")], moving: "B", toSlot: 2, inRow: everything)
        XCTAssertEqual(ids(r), ["A", "C", "B", "D"])
    }

    func testMovingLeftAndToTheEnds() {
        let list = [app("A"), app("B"), app("C"), app("D")]
        XCTAssertEqual(ids(AppManager.reordered(list, moving: "D", toSlot: 1, inRow: everything)), ["A", "D", "B", "C"])
        XCTAssertEqual(ids(AppManager.reordered(list, moving: "C", toSlot: 0, inRow: everything)), ["C", "A", "B", "D"])
        XCTAssertEqual(ids(AppManager.reordered(list, moving: "A", toSlot: 3, inRow: everything)), ["B", "C", "D", "A"])
    }

    func testFoldersMoveAmongTheFolders() {
        // Apps and folders interleaved in the list; the stacks group counts only folders.
        let list = [app("A"), folder("/F1"), app("B"), folder("/F2"), folder("/F3")]
        let folders: (DockApp) -> Bool = { $0.isFolder }
        let r = AppManager.reordered(list, moving: "__folder__/F1", toSlot: 1, inRow: folders)   // after F2
        XCTAssertEqual(ids(r).filter { $0.hasPrefix("__folder__") }, ["__folder__/F2", "__folder__/F1", "__folder__/F3"])
        XCTAssertEqual(ids(r).filter { !$0.hasPrefix("__folder__") }, ["A", "B"], "the apps keep their order")
    }

    func testSlotCountsTheIconsBeforeTheDropPoint() {
        let centres: [CGFloat] = [20, 60, 100]            // the group without the dragged icon
        XCTAssertEqual(DockView.slot(forDrop: 5, centres: centres, descending: false), 0)
        XCTAssertEqual(DockView.slot(forDrop: 80, centres: centres, descending: false), 2)
        XCTAssertEqual(DockView.slot(forDrop: 500, centres: centres, descending: false), 3)
        // Down a vertical dock y grows upwards: "before" is above.
        XCTAssertEqual(DockView.slot(forDrop: 70, centres: [300, 200, 100, 20], descending: true), 3)
    }

    func testDoubleClickOnTheBarDoesWhatEachEraDid() {
        XCTAssertEqual(TitleBarOverlayController.Style.platinum.doubleClickAction, .collapse, "Mac OS 8/9: WindowShade")
        XCTAssertEqual(TitleBarOverlayController.Style.system7.doubleClickAction, .collapse, "System 7.5's WindowShade")
        XCTAssertNil(TitleBarOverlayController.Style.system6.doubleClickAction)
        XCTAssertEqual(TitleBarOverlayController.Style.luna.doubleClickAction, .zoom, "Windows maximised")
        XCTAssertEqual(TitleBarOverlayController.Style.snowLights.doubleClickAction, .minimize, "10.6 minimised")
    }

    func testATakenOffStackFolderStaysOffAndOneAddedByHandStays() {
        // Lastenheft 39: pinned when the theme wants it…
        XCTAssertEqual(AppManager.folderSync(active: true, present: false, autoPinned: false, unpinned: false), .add)
        // …not again once the user took it off,
        XCTAssertEqual(AppManager.folderSync(active: true, present: false, autoPinned: false, unpinned: true), .keep)
        // taken out in a theme without stacks only where the theme pinned it,
        XCTAssertEqual(AppManager.folderSync(active: false, present: true, autoPinned: true, unpinned: false), .remove)
        XCTAssertEqual(AppManager.folderSync(active: false, present: true, autoPinned: false, unpinned: false), .keep)
    }

    func testSnowLeopardHasThreeStacksWithPreviews() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources/Themes/MacOSX-SnowLeopard.retromactheme")
        let c = try ThemeBundle(url: url, isBuiltIn: true).config
        XCTAssertTrue(c.hasApplicationsStack && c.hasDocumentsStack && c.hasFolderStacks)
        XCTAssertTrue(c.hasStackPreview)
        XCTAssertEqual(c.finder, "snowleopard", "Macintosh HD and the stacks open 10.6's Finder")
    }

    func testTheSnowLeopardFinderGroupsItsSidebar() {
        // Lastenheft 39: DEVICES with the startup disk, SHARED with Network, PLACES ending in Downloads.
        let rows = FinderSidebar.rows(snow: true, volumes: [URL(fileURLWithPath: "/")])
        let headers = rows.compactMap { if case let .header(t) = $0 { return t } else { return nil } }
        XCTAssertEqual(headers, ["DEVICES", "SHARED", "PLACES"])
        XCTAssertEqual(rows[1], .place(FileManager.default.displayName(atPath: "/"), URL(fileURLWithPath: "/"), "disk"))
        if case let .place(name, _, _) = rows.last! { XCTAssertEqual(name, "Downloads") } else { XCTFail() }
        // Tiger keeps its flat list with the rule.
        XCTAssertTrue(FinderSidebar.rows(snow: false, volumes: []).contains(.rule))
        XCTAssertFalse(FinderSidebar.rows(snow: false, volumes: []).contains { if case .header = $0 { return true } else { return false } })
    }
}

