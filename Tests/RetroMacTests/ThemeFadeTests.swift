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

    /// An alert's own run loop (the offer to restart the apps): the fade once stayed black over it.
    func testTheFadeGoesOnUnderAnOpenAlert() throws {
        var ran = 0
        splash.cover(for: try theme(), soft: true) { ran += 1 }
        let end = Date().addingTimeInterval(4)
        while splash.dark != .no, Date() < end { RunLoop.main.run(mode: .modalPanel, before: Date().addingTimeInterval(0.05)) }
        XCTAssertEqual(splash.dark, .no)
        XCTAssertEqual(ran, 1)
    }

    func testANewThemeClosesTheOldOneOffer() {
        let alert = NSPanel(contentRect: NSRect(x: -20000, y: -20000, width: 10, height: 10), styleMask: [.borderless], backing: .buffered, defer: false)
        alert.alphaValue = 0
        SystemTweaksAdapter.offer = alert
        func later(_ wait: TimeInterval, _ step: @escaping () -> Void) -> Timer {
            let t = Timer(timeInterval: wait, repeats: false) { _ in step() }
            RunLoop.main.add(t, forMode: .common); return t
        }
        let withdraw = later(0.1) { SystemTweaksAdapter.withdrawOffer() }, tooLate = later(3) { NSApp.stopModal(withCode: .cancel) }
        XCTAssertEqual(NSApplication.shared.runModal(for: alert), .abort)
        withdraw.invalidate(); tooLate.invalidate(); alert.orderOut(nil)
        SystemTweaksAdapter.offer = nil
    }

    func testEscapeEndsTheFadeAndTheSwitchStillHappens() throws {
        for state in [SplashController.Darkness.falling, .full, .lifting] {
            var ran = 0
            splash.cover(for: try theme(), soft: true) { ran += 1; HeldKeys.releaseAll() }   // as a new theme does
            if state != .falling { wait(until: state, 4) }
            XCTAssertTrue(HeldKeys.isHeld, "the switch let go of Escape")
            HeldKeys.pressForTesting(.escape)
            XCTAssertEqual(splash.dark, .no, "\(state)")
            XCTAssertFalse(HeldKeys.isHeld)
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            XCTAssertEqual(ran, 1, "\(state)")
        }
    }

    /// Pressed while the main thread is busy with the new desktop, and let go before it is free again.
    func testEscapeIsHeardWhileTheDesktopIsBeingBuilt() throws {
        let real = SplashController.escapeDown, from = Atomic(Double.infinity)
        defer { SplashController.escapeDown = real }
        SplashController.escapeDown = { (0.1...0.3).contains(ProcessInfo.processInfo.systemUptime - from.value) }
        var ran = 0
        splash.cover(for: try theme(), soft: true) { ran += 1; from.value = ProcessInfo.processInfo.systemUptime; usleep(500_000) }
        let end = Date().addingTimeInterval(2)
        while ran == 0, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(splash.dark, .no)
        XCTAssertEqual(ran, 1)
    }

    private final class Atomic {
        private let lock = NSLock(); private var v: Double
        init(_ v: Double) { self.v = v }
        var value: Double { get { lock.withLock { v } } set { lock.withLock { v = newValue } } }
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

    /// The Mac's Dock restarts in the middle of a switch and macOS brings every window back.
    func testTheDesktopIsLookedAfterUntilNothingComesBack() {
        let t = Date()
        var c = DesktopClearing(started: t)
        c.look(found: [1, 2], shellUp: true, at: t + 0.1)
        c.look(found: [], shellUp: true, at: t + 0.4)
        XCTAssertFalse(c.done)                                   // too early: own windows and the new dock come first
        c.restart("com.apple.dock")
        XCTAssertEqual(c.asked, [])
        c.look(found: [], shellUp: false, at: t + 1)             // the Dock is still on its way
        c.look(found: [1, 2], shellUp: true, at: t + 1.3)        // and the windows are back
        c.look(found: [], shellUp: true, at: t + 1.6)
        c.look(found: [], shellUp: true, at: t + 1.95)
        XCTAssertFalse(c.done)
        c.look(found: [], shellUp: true, at: t + 2.25)
        XCTAssertTrue(c.done)
        c.restart("com.apple.finder")                            // a late one starts it again
        XCTAssertFalse(c.done)
    }

    func testAWindowThatRefusesIsNotWaitedFor() {
        let t = Date()
        var c = DesktopClearing(started: t)
        c.look(found: [7], shellUp: true, at: t + 0.9)
        c.look(found: [7], shellUp: true, at: t + 1.2)
        c.look(found: [7], shellUp: true, at: t + 1.5)
        XCTAssertTrue(c.done)
        // And a Dock that never comes back does not keep the screen dark.
        var stuck = DesktopClearing(started: t)
        stuck.restart("com.apple.dock")
        stuck.look(found: [], shellUp: false, at: t + 5.9)
        XCTAssertFalse(stuck.done)
        stuck.look(found: [], shellUp: false, at: t + 6)
        XCTAssertTrue(stuck.done)
    }

    func testOwnToolsGoIntoTheirButtons() {
        let w = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 50, height: 50), styleMask: [.borderless], backing: .buffered, defer: true)
        let open = PanelTask(), closed = PanelTask()
        open.opened(w); closed.opened(w); closed.closed()
        XCTAssertTrue(PanelTask.holds(w))
        PanelTask.minimizeAll()
        XCTAssertTrue(open.minimized)
        XCTAssertFalse(closed.minimized)
        open.closed()
        XCTAssertFalse(PanelTask.holds(w))
    }
}
