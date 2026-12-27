import XCTest
import SwiftUI
@testable import RetroMac

/// The Themes menu and the flyout list the youngest era first; the flyout's Quick Access
/// keeps one row of eight per family tab.
final class QuickAccessTabsTests: XCTestCase {
    private func themes() throws -> [ThemeBundle] {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Resources/Themes")
        return try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "retromactheme" }
            .map { try ThemeBundle(url: $0, isBuiltIn: true) }
    }

    func testYoungestEraFirst() throws {
        let apple = ThemeManager.byAge(try themes().filter { ThemeManager.category(of: $0) == "Apple" })
        let years = apple.compactMap { $0.config.release?.year }
        XCTAssertEqual(years, years.sorted(by: >))
        XCTAssertEqual(apple.first?.name, "Mavericks")
        let i = apple.firstIndex { $0.name == "Mac OS X Tiger" }!, j = apple.firstIndex { $0.name == "Mac OS X" }!
        XCTAssertLessThan(i, j, "10.4 before 10.0")
    }

    func testAppleAndWindowsThemesWearTheirLogo() throws {
        let all = try themes()
        for t in all where ThemeManager.category(of: t) == "Apple" { XCTAssertNotNil(ThemeManager.familyLogo(for: t), t.name) }
        // The Windows logo is a file of the app's, which the test runner has not got.
        // Windows XP · Aqua and · BeOS never existed: they stand under What if, not among XP's.
        for t in all where t.name.hasPrefix("Windows") {
            XCTAssertEqual(ThemeManager.category(of: t), t.name.contains(" · ") ? "What if" : "Windows", t.name)
        }
        XCTAssertEqual(ThemeManager.displayName(for: "NeXTSTEP"), "NeXTSTEP")
        let xp = all.first { $0.name == "Windows XP" }!, tiger = all.first { $0.name == "Mac OS X Tiger" }!
        XCTAssertNotNil(ThemeManager.familyLogo(for: tiger))
        XCTAssertNotNil(ThemeManager.familyLogo(for: all.first { $0.name.lowercased().contains("rhapsody") }!), "Rhapsody is Apple's too")
        XCTAssertEqual(ThemeManager.displayName(for: xp.name, marker: false), "Windows XP")
        if let futurama = all.first(where: { $0.name.lowercased().contains("futurama") }) {
            XCTAssertNil(ThemeManager.familyLogo(for: futurama), "the others keep the 💯")
        }
    }

    func testPreviousSlotsGoToTheirTabFirstThenTheFamilyFills() {
        typealias T = LauncherModel.ThemeItem
        let items = [T(name: "Win7", icon: nil, tab: "Windows"), T(name: "ML", icon: nil, tab: "Apple"),
                     T(name: "XP", icon: nil, tab: "Windows"), T(name: "BeOS", icon: nil, tab: "Various")]
        let tabs = LauncherView.sorted(previous: ["XP", "", "Gone"], into: items)
        XCTAssertEqual(tabs["Windows"], ["XP", "Win7"])
        XCTAssertEqual(tabs["Apple"], ["ML"])
        XCTAssertEqual(tabs["Various"], ["BeOS"])
        let many = (0..<12).map { T(name: "A\($0)", icon: nil, tab: "Apple") }
        XCTAssertEqual(LauncherView.sorted(previous: [], into: many)["Apple"]?.count, 8)
    }

    /// Whoever had tabs before *What if* came keeps them as they are, a crossover they had put into
    /// Various too, and gets the new one filled once.
    func testTheNewTabFillsOnceAndTouchesNoOther() throws {
        let all = ThemeManager.byAge(try themes())
        let items = all.map { LauncherModel.ThemeItem(name: $0.name, icon: nil, tab: ThemeManager.quickAccessTab(of: $0)) }
        let mine = ["Apple": ["Mac OS 9", ""], "Windows": [], "Various": ["Windows XP · Aqua", ""]]
        let once = LauncherView.prefilled(mine, previous: [], themes: items)
        for (tab, slots) in mine { XCTAssertEqual(once[tab], slots, tab) }
        XCTAssertEqual(once["What if"], ["Mac OS X · BeOS", "Mac OS X · Luna", "Windows XP · Aqua", "Windows XP · BeOS"], "the hosts' years, then by name")
        var emptied = once; emptied["What if"] = [""]
        XCTAssertEqual(LauncherView.prefilled(emptied, previous: [], themes: items), emptied)
        XCTAssertEqual(LauncherView.prefilled([:], previous: [], themes: items)["What if"]?.count, 4)
        XCTAssertEqual(LauncherView.tabs, ["Apple", "Windows", "Various", "What if"])
    }
}

/// With RETROMAC_SNAPSHOT_DIR set, the flyout is drawn to flyout.png.
final class FlyoutSnapshotTests: XCTestCase {
    @MainActor
    func testFlyoutDraws() throws {
        guard let out = ProcessInfo.processInfo.environment["RETROMAC_SNAPSHOT_DIR"] else { throw XCTSkip("snapshot only") }
        let host = NSHostingView(rootView: LauncherView(onClose: {}))
        host.frame = NSRect(x: 0, y: 0, width: 320, height: 640)
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        host.frame.size = size
        host.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("flyout.png"))
    }
}
