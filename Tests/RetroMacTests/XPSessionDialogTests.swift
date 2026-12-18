import XCTest
@testable import RetroMac

/// Leaving the session from the Start menus of 95 to XP: nothing happens to the Mac without a
/// second, deliberate choice. With RETROMAC_SNAPSHOT_DIR set the two windows are drawn there.
final class XPSessionDialogTests: XCTestCase {
    private var asked: [String] = [], ran: [SessionCommand] = []
    private var ask = SessionCommand.ask, perform = SessionCommand.perform, canSleep = SessionCommand.canSleep
    private let dialog = XPSessionDialog.shared

    override func setUp() {
        ask = SessionCommand.ask; perform = SessionCommand.perform; canSleep = SessionCommand.canSleep
        SessionCommand.ask = { [unowned self] q in asked.append(q.button); return false }
        SessionCommand.perform = { [unowned self] c in ran.append(c) }
        SessionCommand.canSleep = { true }
    }
    override func tearDown() {
        dialog.close()
        SessionCommand.ask = ask; SessionCommand.perform = perform; SessionCommand.canSleep = canSleep
    }
    private func key(_ code: UInt16) throws {
        try XCTUnwrap(dialog.view).keyDown(with: try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                                                              characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)))
    }
    private func turn() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }

    func testTheClassicMenusAskAndXPOpensItsWindow() {
        SessionCommand.shutDown.runFromStartMenu(xp: false); SessionCommand.logOff.runFromStartMenu(xp: false); turn()
        XCTAssertEqual(asked, [L("Shut Down"), L("Log Out")]); XCTAssertFalse(dialog.isVisible)
        SessionCommand.shutDown.runFromStartMenu(xp: true); turn()
        XCTAssertEqual(dialog.view?.buttons.map(\.label), ["Stand By", "Turn Off", "Restart", "Cancel"])
        SessionCommand.logOff.runFromStartMenu(xp: true); turn()
        XCTAssertEqual(dialog.view?.buttons.map(\.label), ["Switch User", "Log Off", "Cancel"])
        XCTAssertEqual(ran, []); XCTAssertEqual(asked.count, 2)
    }

    /// No Start menu of Windows reaches the Mac past the question.
    func testNoStartMenuCallsTheMacItself() throws {
        let dock = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources/Dock/DockView.swift")
        XCTAssertFalse(try String(contentsOf: dock, encoding: .utf8).contains("\\\"System Events\\\" to"))
    }

    func testReturnAndEscapeCancel() throws {
        for code: UInt16 in [36, 53] {
            dialog.show(.turnOff); try key(code)
            XCTAssertFalse(dialog.isVisible)
        }
        XCTAssertEqual(ran, [])
    }

    func testAChoiceRunsOnceAndClosesTheWindow() throws {
        dialog.show(.turnOff)
        try key(124); XCTAssertEqual(dialog.view?.focus, 0, "from Cancel on to the first picture")
        try key(124); try key(36)
        XCTAssertEqual(ran, [.shutDown]); XCTAssertFalse(dialog.isVisible)
        dialog.show(.turnOff); dialog.view?.buttons[2].press()
        XCTAssertEqual(ran, [.shutDown, .restart]); XCTAssertEqual(asked, [])
    }

    func testWhatTheMacCannotDoIsPassedOver() throws {
        dialog.show(.logOff)
        let switchUser = try XCTUnwrap(dialog.view?.buttons[0])
        XCTAssertFalse(switchUser.isEnabled); XCTAssertNotNil(switchUser.toolTip); XCTAssertFalse(switchUser.accessibilityPerformPress())
        try key(48); XCTAssertEqual(dialog.view?.focus, 1)
        XCTAssertTrue(dialog.isVisible); XCTAssertEqual(ran, [])
    }

    func testTheScreenTurnsGrayAsXPsDid() throws {
        XCTAssertEqual(XPSessionDialog.gray(after: 0), 0); XCTAssertEqual(XPSessionDialog.gray(after: 16), 0.947, accuracy: 0.001)
        XCTAssertEqual(XPSessionDialog.gray(after: 99), XPSessionDialog.gray(after: 16))
        // White ended at 239 and pure red at 21, 9, 9.
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 2, height: 1, bitsPerComponent: 8, bytesPerRow: 8, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        ctx.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 1, y: 0, width: 1, height: 1))
        let rep = NSBitmapImageRep(cgImage: try XCTUnwrap(XPSessionDialog.gray(try XCTUnwrap(ctx.makeImage()))))
        let k = XPSessionDialog.gray(after: 16)
        func end(_ x: Int, from c: Double) -> Double { c * (1 - k) + Double(rep.colorAt(x: x, y: 0)?.redComponent ?? 0) * 255 * k }
        XCTAssertEqual(end(0, from: 255), 239, accuracy: 2.5)
        XCTAssertEqual(end(1, from: 255), 21, accuracy: 9); XCTAssertEqual(end(1, from: 0), 9, accuracy: 8)
    }

    func testTheWindowsAreDrawn() throws {
        guard let dir = ProcessInfo.processInfo.environment["RETROMAC_SNAPSHOT_DIR"] else { return }
        for (kind, name) in [(XPSessionDialog.Kind.turnOff, "xp-turn-off"), (.logOff, "xp-log-off")] {
            let v = XPSessionView(kind: kind)
            for s in [1, 2] {
                let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 314 * s, pixelsHigh: 200 * s, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                         isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
                rep.size = v.bounds.size
                v.cacheDisplay(in: v.bounds, to: rep)
                try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name)@\(s)x.png"))
            }
        }
    }
}
