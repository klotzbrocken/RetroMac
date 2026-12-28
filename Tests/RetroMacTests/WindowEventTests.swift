import XCTest
@testable import RetroMac

/// What the WindowServer's events say, without a WindowServer.
final class WindowEventTests: XCTestCase {
    private typealias API = PrivateWindowAPI

    private func wid(_ event: UInt32, _ bytes: [UInt8]) -> CGWindowID {
        bytes.withUnsafeBytes { API.windowID(event: event, payload: $0) }
    }

    func testCreateAndDestroyNameTheWindowAfterTheSpace() {
        let payload: [UInt8] = [7, 0, 0, 0, 0, 0, 0, 0, 0x39, 0x30, 0, 0]   // Space 7, window 12345, packed
        XCTAssertEqual(wid(API.EVENT_WINDOW_CREATE, payload), 12345)
        XCTAssertEqual(wid(API.EVENT_WINDOW_DESTROY, payload), 12345)
        XCTAssertEqual(wid(API.EVENT_WINDOW_DESTROY, Array(payload.prefix(8))), 0)   // never past the end
    }

    func testTheOtherEventsNameItFirst() {
        for e in [API.EVENT_WINDOW_MOVE, API.EVENT_WINDOW_RESIZE, API.EVENT_WINDOW_SHOWN, API.EVENT_WINDOW_MINIMIZE] {
            XCTAssertEqual(wid(e, [0x39, 0x30, 0, 0]), 12345)
        }
        XCTAssertEqual(wid(API.EVENT_WINDOW_MOVE, [1, 2]), 0)
        XCTAssertEqual(wid(API.EVENT_FRONT_CHANGE, [0x39, 0x30, 0, 0]), 0)
        XCTAssertEqual(API.windowID(event: API.EVENT_WINDOW_MOVE, payload: UnsafeRawBufferPointer(start: nil, count: 0)), 0)
    }

    func testHiddenWindowsAreWatchedUntilTheyComeBack() {
        let before = API.hidden
        defer { API.hidden.forEach(API.noteShown); before.forEach(API.noteHidden) }
        before.forEach(API.noteShown)
        API.noteHidden(5); API.noteHidden(6); API.noteHidden(5); API.noteHidden(0)
        XCTAssertEqual(API.hidden, [6, 5])
        API.noteShown(6)
        XCTAssertEqual(API.hidden, [5])
        (100..<200).forEach { API.noteHidden($0) }
        XCTAssertEqual(API.hidden.count, 64)
        XCTAssertEqual(API.hidden.last, 199)
    }

    func testMissionControlsBackdrop() {
        let displays = [CGRect(x: 0, y: 0, width: 1470, height: 956), CGRect(x: 1470, y: 0, width: 1920, height: 1080)]
        func hit(_ owner: String?, _ layer: Int?, _ b: CGRect) -> Bool {
            MissionControlWatch.isBackdrop(owner: owner, layer: layer, bounds: b, displays: displays)
        }
        XCTAssertTrue(hit("WindowManager", 19, displays[1]))
        XCTAssertFalse(hit("Dock", 19, displays[0]))
        XCTAssertFalse(hit("WindowManager", 0, displays[0]))
        XCTAssertFalse(hit("WindowManager", 19, displays[0].insetBy(dx: 1, dy: 0)))
        XCTAssertFalse(hit(nil, nil, displays[0]))
    }

    func testNoPhotographsWhileMissionControlHasTheWindowsShrunken() {
        let now = Date()
        XCTAssertTrue(MissionControlWatch.shrunken(open: true, closedAt: .distantPast, now: now))
        XCTAssertTrue(MissionControlWatch.shrunken(open: false, closedAt: now.addingTimeInterval(-0.3), now: now))
        XCTAssertFalse(MissionControlWatch.shrunken(open: false, closedAt: now.addingTimeInterval(-0.7), now: now))
        XCTAssertFalse(TitleBarOverlayController.capturesAllowed(dragging: false, buttons: 0, shrunken: true))
        XCTAssertTrue(TitleBarOverlayController.capturesAllowed(dragging: false, buttons: 0, shrunken: false))
    }
}
