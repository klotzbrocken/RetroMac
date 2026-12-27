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

    /// The line sits in the middle of the black (looked at in 1x and 2x).
    func testTheLineNamesTheTheme() throws {
        let name = "Setting up Windows XP \u{00B7} BeOS\u{2026}", size = CGSize(width: 900, height: 300)
        for scale in [1.0, 2.0] {
            let black = CALayer(); black.backgroundColor = NSColor.black.cgColor; black.frame = CGRect(origin: .zero, size: size)
            let line = SplashController.captionLayer(name, in: black.bounds, scale: scale)
            XCTAssertEqual(line.frame.midY, size.height / 2, accuracy: 1)
            black.addSublayer(line)
            guard let dir = ProcessInfo.processInfo.environment["RETROMAC_SNAPSHOT_DIR"] else { continue }
            let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale), bitsPerSample: 8,
                                                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            let ctx = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: rep)).cgContext
            ctx.scaleBy(x: scale, y: scale)
            line.displayIfNeeded(); black.render(in: ctx)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("fade-line@\(Int(scale))x.png"))
        }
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
