import XCTest
@testable import RetroMac

/// Mountain Lion's own About This Mac, Apple menu and Downloads pile. With RETROMAC_SNAPSHOT_DIR set
/// the About window and the pile are drawn to ml-about.png and ml-pile.png.
final class MountainLionMenuTests: XCTestCase {
    func testAboutReadsThisMac() {
        let f = MountainLionAboutWindow.facts()
        XCTAssertTrue(f.version.hasPrefix("Version \(ProcessInfo.processInfo.operatingSystemVersion.majorVersion)."))
        XCTAssertFalse(f.processor.isEmpty)
        XCTAssertTrue(f.memory.hasSuffix(" GB"))
        XCTAssertFalse(f.disk.isEmpty)
    }

    /// The window speaks for 10.8.5 on any Mac, the hardware lines stay this Mac's.
    @MainActor
    func testAboutSaysTenEightFive() throws {
        MountainLionAboutWindow.shared.show(.mountainLion)
        let w = try XCTUnwrap(NSApp.windows.first { $0.title == "About This Mac" && $0.isVisible })
        defer { w.close() }
        let texts = w.contentView!.subviews.compactMap { ($0 as? NSTextField)?.stringValue }
        XCTAssertTrue(texts.contains("Version 10.8.5"))
        XCTAssertFalse(texts.contains(MountainLionAboutWindow.facts().version))
        XCTAssertTrue(texts.contains(MountainLionAboutWindow.facts().processor))
        XCTAssertTrue(texts.contains { $0.contains("Hardware from this Mac") })
    }

    func testTheMenuIsTenEightsRowForRow() {
        let titles = AppleMenuController.shared.mountainLionItems().map(\.title)
        XCTAssertEqual(Array(titles.prefix(4)), ["About This Mac", "Software Update\u{2026}", "App Store\u{2026}", ""])
        XCTAssertTrue(titles.contains("Force Quit\u{2026}"))
        XCTAssertTrue(titles.contains("Restart\u{2026}"))
        XCTAssertTrue(titles.last?.hasPrefix("Log Out ") == true)
        XCTAssertFalse(titles.contains("Location"))
    }

    func testSnowLeopardsMenuIsTenSixsRowForRow() {
        let titles = AppleMenuController.shared.snowLeopardItems().map(\.title)
        XCTAssertEqual(Array(titles.prefix(8)), ["About This Mac", "Software Update\u{2026}", "App Store\u{2026}", "",
                                                 "System Preferences\u{2026}", "Dock", "Location", ""])
        // Lastenheft 39: the row says what it opens, the Force Quit window with ⌥⌘⎋, never an app's name.
        let force = AppleMenuController.shared.snowLeopardItems().first { $0.title.hasPrefix("Force Quit") }
        XCTAssertEqual(force?.title, "Force Quit\u{2026}")
        XCTAssertEqual(force?.shortcut, "\u{2325}\u{2318}\u{238B}")
        XCTAssertEqual(AppleMenuController.shared.tigerItems().map(\.title)[2], "Mac OS X Software\u{2026}", "10.4 had no App Store")
        XCTAssertEqual(Array(titles.suffix(5)), ["Sleep", "Restart\u{2026}", "Shut Down\u{2026}", "", "Log Out \(NSFullUserName())\u{2026}"])
    }

    @MainActor
    func testSnapshots() throws {
        guard let dir = ProcessInfo.processInfo.environment["RETROMAC_SNAPSHOT_DIR"] else { return }
        MountainLionAboutWindow.shared.show()
        let about = try XCTUnwrap(NSApp.windows.first { $0.title == "About This Mac" }?.contentView)
        RunLoop.main.run(until: Date().addingTimeInterval(2))
        if let rep = about.bitmapImageRepForCachingDisplay(in: about.bounds) {
            about.cacheDisplay(in: about.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("ml-about.png"))
        }
        let downloads = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads").path
        let newest = StackOptions.contents(of: URL(fileURLWithPath: downloads), sort: .dateAdded).prefix(3)
        let pile = StackPreview.pile(newest.map { (NSWorkspace.shared.icon(forFile: $0.path), false) }, size: 128)
        let rep = NSBitmapImageRep(data: pile.tiffRepresentation!)!
        try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("ml-pile.png"))
    }
}
