import XCTest
@testable import RetroMac

/// Lastenheft Stream-Player, section 6: QuickTime Player 5 on Mac OS X 10.0 against its capture
/// (laufzeit/cheetah-aktiv-paar.png, the case at 352 × 233 round a 160 × 120 film).
final class StreamPlayerQT5Tests: XCTestCase {
    private final class FakeControls: StreamPlayerControls {
        var volumes: [Float] = [], seeks: [Double] = [], steps: [Double] = [], toggles = 0
        func togglePlay() { toggles += 1 }
        func stop() {}
        func seek(to seconds: Double) { seeks.append(seconds) }
        func step(_ seconds: Double) { steps.append(seconds) }
        var scans: [Int] = [], scanEnds = 0
        func beginScan(direction: Int) { scans.append(direction) }
        func endScan() { scanEnds += 1 }
        func setVolume(_ v: Float) { volumes.append(v) }
        func toggleMute() {}
        func toggleFullscreen() {}
        func zoomPlayer() {}
        func closePlayer() {}
        func minimizePlayer() {}
        func retry() {}
        func channelMenu() -> NSMenu { NSMenu() }
    }

    private func skin(volume: Float = 0.5, range: ClosedRange<Double>? = 0...15) -> QuickTime5Skin {
        let s = QuickTime5Skin(media: NSView())
        s.frame = NSRect(x: 0, y: 0, width: 352, height: 233)
        var st = StreamPlayerState(); st.title = "RETRO.MOV"; st.volume = volume; st.range = range; st.time = 1
        s.state = st
        s.layout()
        return s
    }

    /// A mouse event at a point of the (flipped, window-less) skin.
    private func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: 233 - y), modifierFlags: [], timestamp: 0,
                           windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    private func sliders(_ s: QuickTime5Skin) -> [String] {
        (s.accessibilityChildren() ?? []).compactMap { $0 as? NSAccessibilityElement }
            .filter { $0.accessibilityRole() == .slider }.compactMap { $0.accessibilityLabel() }
    }

    func testQuickTime5MatchesTheCapture() {
        let s = skin()
        // 24 rows of title strip above the film, 89 of controller below, 9 pixels of metal at each side;
        // the capture's small film sits in the controller's minimum width, centred.
        XCTAssertEqual(s.frameSize(forMedia: NSSize(width: 160, height: 120)), NSSize(width: 178, height: 233))
        XCTAssertEqual(s.minimumSize.width, 352, "the speaker, slider, five buttons and TV fit side by side as captured")
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 352, height: 233), styleMask: [.borderless], backing: .buffered, defer: false)
        win.contentAspectRatio = NSSize(width: 160, height: 120)
        win.contentView = s
        s.frame = NSRect(x: 0, y: 0, width: 352, height: 233)
        s.layout()
        XCTAssertEqual(s.media.frame, NSRect(x: 96, y: 24, width: 160, height: 120))
        // A film as wide as the case fills it; growing the window grows only the picture.
        win.contentAspectRatio = NSSize(width: 16, height: 9)
        s.frame.size = s.frameSize(forMedia: NSSize(width: 640, height: 360))
        XCTAssertEqual(s.frame.size, NSSize(width: 658, height: 473))
        s.layout()
        XCTAssertEqual(s.media.frame, NSRect(x: 9, y: 24, width: 640, height: 360))
        XCTAssertLessThanOrEqual(s.minimumSize.height, 233)
        XCTAssertGreaterThan(s.minimumSize.height, s.frameSize(forMedia: .zero).height)
    }

    func testDraggingTheVolumeKnob() {
        let s = skin(), c = FakeControls()
        s.controls = c
        // The knob travels 33 pixels, its centre from x 31.5 (silence) to 64.5 (full).
        s.mouseDown(with: mouse(.leftMouseDown, 48, 191))
        XCTAssertEqual(try XCTUnwrap(c.volumes.last), 0.5, accuracy: 0.001)
        s.mouseDragged(with: mouse(.leftMouseDragged, 70, 191))
        s.mouseUp(with: mouse(.leftMouseUp, 70, 191))
        XCTAssertEqual(try XCTUnwrap(c.volumes.last), 1, "dragged past the end: full")
        s.mouseDown(with: mouse(.leftMouseDown, 64, 191))
        s.mouseDragged(with: mouse(.leftMouseDragged, 20, 191))
        s.mouseUp(with: mouse(.leftMouseUp, 20, 191))
        XCTAssertEqual(try XCTUnwrap(c.volumes.last), 0, "and back past the start: silent")
        let slider = (s.accessibilityChildren() ?? []).compactMap { $0 as? NSAccessibilityElement }
            .first { $0.accessibilityRole() == .slider && $0.accessibilityLabel() == "Volume" }
        XCTAssertTrue(try XCTUnwrap(slider).accessibilityPerformIncrement())
        XCTAssertEqual(try XCTUnwrap(c.volumes.last), 0.1, accuracy: 0.001)
    }

    func testThePositionTrackOnlyWithSomethingToSeek() {
        let s = skin(), c = FakeControls()
        s.controls = c
        // The track runs from x 60 to 337: its middle is halfway.
        s.mouseDown(with: mouse(.leftMouseDown, 198.5, 162))
        s.mouseUp(with: mouse(.leftMouseUp, 198.5, 162))
        XCTAssertEqual(try XCTUnwrap(c.seeks.last), 7.5, accuracy: 0.1)
        XCTAssertEqual(sliders(s), ["Volume", "Position"])
        let live = skin(range: nil)
        live.controls = c
        XCTAssertEqual(sliders(live), ["Volume"], "a live stream has no position slider")
        let n = c.seeks.count
        live.mouseDown(with: mouse(.leftMouseDown, 198, 162))
        live.mouseUp(with: mouse(.leftMouseUp, 198, 162))
        XCTAssertEqual(c.seeks.count, n)
        // Nor the buttons that move through it.
        let names = (live.accessibilityChildren() ?? []).compactMap { ($0 as? NSAccessibilityElement)?.accessibilityLabel() }
        XCTAssertFalse(names.contains("Go to start"))
        XCTAssertTrue(names.contains("Play, paused"))
    }

    func testTheTransportButtons() {
        let s = skin(), c = FakeControls()
        s.controls = c
        for (x, y) in [(176.5, 200.5), (134.5, 199.5), (218.5, 199.5)] {
            s.mouseDown(with: mouse(.leftMouseDown, x, y))
            s.mouseUp(with: mouse(.leftMouseUp, x, y))
        }
        XCTAssertEqual(c.toggles, 1)
        XCTAssertEqual(c.steps, [-10, 10])
        s.mouseDown(with: mouse(.leftMouseDown, 254.5, 196.5))
        s.mouseUp(with: mouse(.leftMouseUp, 254.5, 196.5))
        XCTAssertEqual(c.seeks.last, 15, "go to the end")
    }

    /// A click on Rewind steps ten seconds; held past the delay it scans until let go, and no step follows.
    func testHoldingRewindScansAndAClickSteps() {
        let s = skin(), c = FakeControls()
        s.controls = c
        s.mouseDown(with: mouse(.leftMouseDown, 134.5, 199.5))
        s.mouseUp(with: mouse(.leftMouseUp, 134.5, 199.5))
        XCTAssertEqual(c.steps, [-10]); XCTAssertEqual(c.scans, [])
        s.mouseDown(with: mouse(.leftMouseDown, 134.5, 199.5))
        RunLoop.main.run(until: Date().addingTimeInterval(StreamScan.holdDelay + 0.15))
        XCTAssertEqual(c.scans, [-1], "held: it winds back")
        s.mouseUp(with: mouse(.leftMouseUp, 134.5, 199.5))
        XCTAssertEqual(c.scanEnds, 1); XCTAssertEqual(c.steps, [-10], "letting go ends the scan without a step")
        // Leaving the button while held ends the scan as well.
        s.mouseDown(with: mouse(.leftMouseDown, 218.5, 199.5))
        RunLoop.main.run(until: Date().addingTimeInterval(StreamScan.holdDelay + 0.15))
        XCTAssertEqual(c.scans, [-1, 1])
        s.mouseDragged(with: mouse(.leftMouseDragged, 218.5, 120))
        XCTAssertEqual(c.scanEnds, 2)
        s.mouseUp(with: mouse(.leftMouseUp, 218.5, 120))
        XCTAssertEqual(c.scanEnds, 2); XCTAssertEqual(c.steps, [-10])
        // A live stream has nothing to wind.
        let live = skin(range: nil)
        live.controls = c
        live.mouseDown(with: mouse(.leftMouseDown, 134.5, 199.5))
        RunLoop.main.run(until: Date().addingTimeInterval(StreamScan.holdDelay + 0.15))
        live.mouseUp(with: mouse(.leftMouseUp, 134.5, 199.5))
        XCTAssertEqual(c.scans, [-1, 1])
    }
}
