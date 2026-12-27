import XCTest
@testable import RetroMac

/// A theme switch without a boot screen: down to black, the steps in their order, up again.
final class ThemeFadeTests: XCTestCase {
    private let splash = SplashController.shared
    private func theme() throws -> ThemeBundle {
        let themes = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Resources/Themes")
        return try ThemeBundle(url: themes.appendingPathComponent("Windows98.retromactheme"), isBuiltIn: true)
    }
    override func setUpWithError() throws {
        try XCTSkipUnless(SplashController.mode(for: theme()) == .desktop && !NSWorkspace.shared.isVoiceOverEnabled)
    }
    override func tearDown() { splash.dismiss() }

    private func wait(until state: SplashController.Darkness, _ seconds: TimeInterval) {
        let end = Date().addingTimeInterval(seconds)
        while splash.dark != state, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        XCTAssertEqual(splash.dark, state)
    }

    func testTheStepsWaitForTheDarkAndKeepTheirOrder() throws {
        var ran: [String] = []
        splash.cover(for: try theme(), soft: true) { ran.append("switch") }
        splash.onceDark { ran.append("dock") }
        splash.cover(for: try theme()) { ran.append("sink") }   // a later step of the same switch
        XCTAssertEqual(ran, [])
        XCTAssertEqual(splash.dark, .falling)
        wait(until: .full, 3)
        XCTAssertEqual(ran, ["switch", "dock", "sink"])
        splash.cover(for: try theme()) { ran.append("late") }   // dark already: at once
        XCTAssertEqual(ran.last, "late")
        wait(until: .lifting, 4)
        wait(until: .no, 3)
        XCTAssertEqual(ran.count, 4)
    }

    func testPickedAgainWhileItGetsLight() throws {
        var ran = 0
        splash.cover(for: try theme(), soft: true) { ran += 1 }
        wait(until: .lifting, 5)
        splash.cover(for: try theme(), soft: true) { ran += 1 }
        XCTAssertEqual(splash.dark, .falling)
        wait(until: .full, 3)
        XCTAssertEqual(ran, 2)
        wait(until: .no, 5)
    }

    func testNothingIsLostWhenTheFadeIsCutShort() throws {
        var ran = 0
        splash.cover(for: try theme(), soft: true) { ran += 1 }
        splash.dismiss()
        XCTAssertEqual(splash.dark, .no)
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))
        XCTAssertEqual(ran, 1)
    }

    func testAThemeComingOnByItselfDoesNotFade() throws {
        var ran = 0
        splash.cover(for: try theme()) { ran += 1 }
        XCTAssertEqual(ran, 1)
        XCTAssertEqual(splash.dark, .no)
    }

    func testTheDesktopIsClearedWithoutClosingAnything() {
        let tracker = MinimizedWindowTracker.shared
        func entry(_ wid: CGWindowID, minimized: Bool) -> MinimizedWindowTracker.Entry {
            .init(pid: 1, bundleID: "a", title: "A", window: AXUIElementCreateApplication(1), isMinimized: minimized, wid: wid)
        }
        tracker.useForTesting([entry(1, minimized: false), entry(2, minimized: true), entry(3, minimized: false)])
        defer { tracker.useForTesting(nil) }
        tracker.clearDesktop()
        XCTAssertEqual(tracker.testLog, ["minimize 1", "minimize 3"])
    }
}
