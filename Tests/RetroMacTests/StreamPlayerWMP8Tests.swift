import XCTest
@testable import RetroMac

final class StreamPlayerWMP8Tests: XCTestCase {
    func testWMP8MatchesTheCapture() {
        let skin = WMP8Skin(media: NSView())
        // laufzeit/xp-film.png: the window is 678 × 536 round a picture of 376 × 344.
        XCTAssertEqual(skin.frameSize(forMedia: NSSize(width: 376, height: 344)), NSSize(width: 678, height: 536))
        skin.frame = NSRect(x: 0, y: 0, width: 678, height: 536)
        skin.layout()
        XCTAssertEqual(skin.media.frame, NSRect(x: 92, y: 87, width: 376, height: 344))
        // Growing the window grows only the picture; the task list and the header keep its corner in place.
        skin.frame.size = skin.frameSize(forMedia: NSSize(width: 640, height: 360))
        skin.layout()
        XCTAssertEqual(skin.media.frame, NSRect(x: 92, y: 87, width: 640, height: 360))
        let minimum = skin.minimumSize
        XCTAssertLessThanOrEqual(minimum.width, 678)
        XCTAssertLessThanOrEqual(minimum.height, 536)
        skin.frame.size = minimum
        skin.layout()
        XCTAssertGreaterThan(skin.media.frame.width, 0)
        XCTAssertGreaterThan(skin.media.frame.height, 0)
    }

    func testWMP8ControlsFollowTheSource() {
        let skin = WMP8Skin(media: NSView())
        skin.frame = NSRect(x: 0, y: 0, width: 678, height: 536)
        func labels() -> [String] { (skin.accessibilityChildren() ?? []).compactMap { ($0 as? NSAccessibilityElement)?.accessibilityLabel() } }
        var st = StreamPlayerState()
        st.title = "Radio"; st.playing = true
        skin.state = st
        XCTAssertTrue(labels().contains { $0.hasPrefix("Volume") })
        XCTAssertFalse(labels().contains { $0.hasPrefix("Position") }, "live: no seek bar")
        XCTAssertFalse(labels().contains("Previous"))
        st.range = 0...60
        skin.state = st
        XCTAssertTrue(labels().contains { $0.hasPrefix("Position") })
        XCTAssertTrue(labels().contains("Previous"))
        st.isWeb = true
        skin.state = st
        XCTAssertFalse(labels().contains { $0.hasPrefix("Volume") }, "a web page keeps its own controls")
        XCTAssertTrue(labels().contains("Close"))
    }
}
