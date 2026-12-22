import XCTest
@testable import RetroMac

/// Lastenheft Stream-Player, section 5: QuickTime Player 4 on Mac OS 9 against its captures
/// (laufzeit/mac9-aktiv-paar.png and macos90-1-3.png, the case at 340 × 367).
final class StreamPlayerQT4Tests: XCTestCase {
    private final class FakeControls: StreamPlayerControls {
        var volumes: [Float] = [], seeks: [Double] = [], toggles = 0
        func togglePlay() { toggles += 1 }
        func stop() {}
        func seek(to seconds: Double) { seeks.append(seconds) }
        func step(_ seconds: Double) {}
        func beginScan(direction: Int) {}
        func endScan() {}
        func setVolume(_ v: Float) { volumes.append(v) }
        func toggleMute() {}
        func toggleFullscreen() {}
        func zoomPlayer() {}
        func closePlayer() {}
        func minimizePlayer() {}
        func retry() {}
        func channelMenu() -> NSMenu { NSMenu() }
    }

    private func skin(volume: Float = 0.5, range: ClosedRange<Double>? = 0...15) -> QuickTime4Skin {
        let s = QuickTime4Skin(media: NSView())
        s.frame = NSRect(x: 0, y: 0, width: 340, height: 367)
        var st = StreamPlayerState(); st.title = "RETRO.MOV"; st.volume = volume; st.range = range; st.time = 1
        s.state = st
        s.layout()
        return s
    }

    /// A mouse event at a point of the (flipped, window-less) skin.
    private func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: 367 - y), modifierFlags: [], timestamp: 0,
                           windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    func testQuickTime4MatchesTheCapture() {
        let s = skin()
        // The case is 340 × 367: a 22-row title strip and two dark rows over the picture, 103 rows of
        // controller below, 10 pixels of metal and well at each side.
        XCTAssertEqual(s.frameSize(forMedia: NSSize(width: 320, height: 240)), NSSize(width: 340, height: 367))
        XCTAssertEqual(s.media.frame, NSRect(x: 10, y: 24, width: 320, height: 240))
        // Growing the window grows only the picture; the case round it keeps its pixels.
        s.frame.size = s.frameSize(forMedia: NSSize(width: 640, height: 360))
        s.layout()
        XCTAssertEqual(s.media.frame, NSRect(x: 10, y: 24, width: 640, height: 360))
        XCTAssertEqual(s.minimumSize.width, 340, "the wheel, LCD, buttons and pill fit side by side as captured")
        XCTAssertLessThanOrEqual(s.minimumSize.height, 367)
        XCTAssertGreaterThan(s.minimumSize.height, s.frameSize(forMedia: .zero).height)
    }

    func testDraggingTheWheelUpRaisesTheVolume() {
        let s = skin(), c = FakeControls()
        s.controls = c
        s.mouseDown(with: mouse(.leftMouseDown, 8, 311))
        s.mouseDragged(with: mouse(.leftMouseDragged, 8, 302))
        s.mouseUp(with: mouse(.leftMouseUp, 8, 302))
        XCTAssertEqual(try XCTUnwrap(c.volumes.last), 0.5 + 9.0 / 36, accuracy: 0.001, "nine pixels up, a quarter louder")
        c.volumes = []
        s.mouseDown(with: mouse(.leftMouseDown, 8, 325))
        s.mouseDragged(with: mouse(.leftMouseDragged, 8, 340))
        s.mouseUp(with: mouse(.leftMouseUp, 8, 340))
        XCTAssertLessThan(try XCTUnwrap(c.volumes.last), 0.75, "dragging down lowers it again")
    }

    func testAClickOnTheWheelStepsAndVoiceOverTurnsIt() {
        let s = skin(), c = FakeControls()
        s.controls = c
        s.mouseDown(with: mouse(.leftMouseDown, 8, 300))
        s.mouseUp(with: mouse(.leftMouseUp, 8, 300))
        XCTAssertEqual(try XCTUnwrap(c.volumes.last), 0.6, accuracy: 0.001, "above the middle: louder")
        let slider = (s.accessibilityChildren() ?? []).compactMap { $0 as? NSAccessibilityElement }
            .first { $0.accessibilityRole() == .slider && $0.accessibilityLabel() == "Volume" }
        XCTAssertTrue(try XCTUnwrap(slider).accessibilityPerformDecrement())
        XCTAssertEqual(try XCTUnwrap(c.volumes.last), 0.5, accuracy: 0.001)
    }

    func testThePositionTrackOnlyWithSomethingToSeek() {
        let s = skin(), c = FakeControls()
        s.controls = c
        s.mouseDown(with: mouse(.leftMouseDown, 63 + 121, 280))   // halfway along the track
        s.mouseUp(with: mouse(.leftMouseUp, 63 + 121, 280))
        XCTAssertEqual(try XCTUnwrap(c.seeks.last), 7.5, accuracy: 0.1)
        func sliders(_ s: QuickTime4Skin) -> [String] {
            (s.accessibilityChildren() ?? []).compactMap { $0 as? NSAccessibilityElement }
                .filter { $0.accessibilityRole() == .slider }.compactMap { $0.accessibilityLabel() }
        }
        XCTAssertEqual(sliders(s), ["Volume", "Position"])
        let live = skin(range: nil)
        live.controls = c
        XCTAssertEqual(sliders(live), ["Volume"], "a live stream has no position slider")
        let n = c.seeks.count
        live.mouseDown(with: mouse(.leftMouseDown, 184, 280))
        XCTAssertEqual(c.seeks.count, n)
    }
}
