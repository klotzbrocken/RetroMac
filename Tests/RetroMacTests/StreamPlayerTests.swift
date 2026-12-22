import XCTest
@testable import RetroMac

/// Lastenheft Stream-Player: the theme players, which theme gets which, and the Windows 95
/// Media Player's geometry against its capture (laufzeit/win95-film.png, 400 × 119).
final class StreamPlayerTests: XCTestCase {
    func testOnlyThemesWithAPlayerGetOne() {
        XCTAssertTrue(StreamPlayerSkinView.type(forThemeID: "com.retromac.microsoft.windows95") == Win95MediaPlayerSkin.self)
        XCTAssertTrue(StreamPlayerSkinView.type(forThemeID: "com.retromac.microsoft.windows98") == WMP64Skin.self)
        XCTAssertTrue(StreamPlayerSkinView.type(forThemeID: "com.retromac.microsoft.windowsxp") == WMP8Skin.self)
        XCTAssertTrue(StreamPlayerSkinView.type(forThemeID: "com.retromac.microsoft.windowsvista") == WMP11Skin.self)
        XCTAssertTrue(StreamPlayerSkinView.type(forThemeID: "com.retromac.microsoft.windows7") == WMP12Skin.self)
        for id in ["com.retromac.apple.macos9-authentic", "com.retromac.apple.macos9"] {
            XCTAssertTrue(StreamPlayerSkinView.type(forThemeID: id) == QuickTime4Skin.self, "both Mac OS 9 themes open QuickTime 4")
        }
        XCTAssertTrue(StreamPlayerSkinView.type(forThemeID: "com.retromac.apple.aqua-cheetah") == QuickTime5Skin.self)
        XCTAssertTrue(StreamPlayerSkinView.type(forThemeID: "com.retromac.microsoft.windowsme") == WMP7Skin.self)
        for id in ["com.retromac.apple.snow-leopard", "com.retromac.apple.mountain-lion", "com.retromac.apple.mavericks"] {
            XCTAssertTrue(StreamPlayerSkinView.type(forThemeID: id) == QuickTimeXSkin.self, id)
        }
        XCTAssertTrue(StreamPlayerSkinView.type(forThemeID: "com.retromac.apple.tiger") == QuickTime7Skin.self)
        for id in ["com.retromac.apple.system6", "com.retromac.microsoft.longhorn4051", nil] {
            XCTAssertNil(StreamPlayerSkinView.type(forThemeID: id), "\(id ?? "no theme") keeps the normal window")
        }
    }

    func testWin95PlayerMatchesTheCapture() {
        let skin = Win95MediaPlayerSkin(media: NSView())
        // The control window was 400 × 119 with no film; the player wraps the film between menu and panel.
        let size = skin.frameSize(forMedia: NSSize(width: 388, height: 0))
        XCTAssertEqual(size, NSSize(width: 400, height: 123))
        skin.frame = NSRect(origin: .zero, size: NSSize(width: 400, height: 119 + 200))
        skin.layout()
        XCTAssertEqual(skin.media.frame, NSRect(x: 6, y: 44, width: 388, height: 319 - 77 - 46))
        XCTAssertGreaterThanOrEqual(skin.minimumSize.width, 400, "the three button groups and the status field fit")
    }

    func testWMP64MatchesTheCapture() {
        let skin = WMP64Skin(media: NSView())
        // laufzeit/win98-film.png: the window is 294 × 370 round a black well of 284 × 126.
        XCTAssertEqual(skin.frameSize(forMedia: NSSize(width: 284, height: 126)), NSSize(width: 294, height: 370))
        skin.frame = NSRect(x: 0, y: 0, width: 294, height: 370)
        skin.layout()
        XCTAssertEqual(skin.media.frame, NSRect(x: 5, y: 67, width: 284, height: 126))
        // Growing the window grows only the picture; the frame round it stays the same.
        skin.frame.size = skin.frameSize(forMedia: NSSize(width: 640, height: 360))
        skin.layout()
        XCTAssertEqual(skin.media.frame.size, NSSize(width: 640, height: 360))
        XCTAssertEqual(skin.minimumSize.width, 294, "the transport row and the volume wedge fit side by side")
        XCTAssertGreaterThan(skin.frameSize(forMedia: .zero).height, 0)
        XCTAssertLessThanOrEqual(skin.minimumSize.height, 370)
    }

    func testWMP7MatchesTheCapture() {
        let skin = WMP7Skin(media: NSView())
        // laufzeit/me-film.png: the window is 678 × 528 round a black picture area of 354 × 353.
        XCTAssertEqual(skin.frameSize(forMedia: NSSize(width: 354, height: 353)), NSSize(width: 678, height: 528))
        skin.frame = NSRect(x: 0, y: 0, width: 678, height: 528)
        skin.layout()
        XCTAssertEqual(skin.media.frame, NSRect(x: 104, y: 84, width: 354, height: 353))
        // Growing the window grows only the picture; taskbar, playlist and transport keep their size.
        skin.frame.size = skin.frameSize(forMedia: NSSize(width: 640, height: 360))
        skin.layout()
        XCTAssertEqual(skin.media.frame, NSRect(x: 104, y: 84, width: 640, height: 360))
        XCTAssertLessThanOrEqual(skin.minimumSize.width, 678)
        XCTAssertGreaterThanOrEqual(skin.minimumSize.height, 498, "the seven taskbar entries stay clear of the logo corner")
    }

    func testQuickTimeXIsTheFilmWithItsControlsOverIt() {
        let skin = QuickTimeXSkin(media: NSView())
        XCTAssertEqual(skin.frameSize(forMedia: NSSize(width: 640, height: 360)), NSSize(width: 640, height: 360), "no frame round the film")
        skin.frame = NSRect(x: 0, y: 0, width: 640, height: 360)
        skin.layout()
        XCTAssertEqual(skin.media.frame, skin.bounds)
        XCTAssertTrue(skin.subviews.last !== skin.media, "the bar and controller lie over the film")
        skin.addSubview(skin.media)   // back from full screen
        XCTAssertTrue(skin.subviews.last !== skin.media)
        skin.state.isWeb = true
        skin.layout()
        XCTAssertEqual(skin.media.frame.minY, 22, "a web page starts under the bar")
    }

    func testQuickTime7FramesTheFilmWithTitleBarAndController() {
        let skin = QuickTime7Skin(media: NSView())
        // Drawn from memory, not a capture: a 22-point title bar above the film, 60 points of controller below, no side frame.
        XCTAssertEqual(skin.frameSize(forMedia: NSSize(width: 640, height: 360)), NSSize(width: 640, height: 442))
        skin.frame = NSRect(x: 0, y: 0, width: 640, height: 442)
        skin.layout()
        XCTAssertEqual(skin.media.frame, NSRect(x: 0, y: 22, width: 640, height: 360))
        XCTAssertLessThanOrEqual(skin.minimumSize.width, 320)
        XCTAssertGreaterThan(skin.minimumSize.height, 82, "some film stays between bar and controller")
        skin.state.isWeb = true
        skin.layout()
        XCTAssertEqual(skin.media.frame, NSRect(x: 0, y: 22, width: 640, height: 442 - 22 - 16), "a web page keeps only the bar and the grip strip")
    }

    func testStreamsOpenTheThemePlayerUnlessChosenOtherwise() {
        let src = try! String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/App/Settings.swift"), encoding: .utf8)
        XCTAssertTrue(src.contains(#"defaults.string(forKey: "tvWindowMode") ?? "theme""#))
    }

    func testHeldButtonsWindFasterTheLongerTheyAreHeld() {
        XCTAssertEqual(StreamScan.rate(scanningFor: 0), 2)
        XCTAssertEqual(StreamScan.rate(scanningFor: 1.9), 2)
        XCTAssertEqual(StreamScan.rate(scanningFor: 2), 4)
        XCTAssertLessThan(StreamScan.holdDelay, 0.5, "a quick click is still a click")
    }

    func testAFilmIsCentredInItsWellKeepingItsShape() {
        let well = NSRect(x: 10, y: 24, width: 320, height: 240)
        XCTAssertEqual(StreamPlayerSkinView.centred(nil, in: well), well, "shape unknown: the whole well")
        XCTAssertEqual(StreamPlayerSkinView.centred(.zero, in: well), well)
        XCTAssertEqual(StreamPlayerSkinView.centred(NSSize(width: 4, height: 3), in: well), well)
        XCTAssertEqual(StreamPlayerSkinView.centred(NSSize(width: 16, height: 9), in: well), NSRect(x: 10, y: 54, width: 320, height: 180))
        XCTAssertEqual(StreamPlayerSkinView.centred(NSSize(width: 9, height: 16), in: well), NSRect(x: 103, y: 24, width: 135, height: 240))
    }

    func testQuickTimeXControllerStaysOnTheFilm() {
        let area = NSRect(x: 0, y: 22, width: 640, height: 338)
        let hud = NSRect(x: 140, y: 290, width: 360, height: 52)
        XCTAssertEqual(QuickTimeXSkin.clamp(hud, in: area), hud)
        XCTAssertEqual(QuickTimeXSkin.clamp(hud.offsetBy(dx: -500, dy: -400), in: area), NSRect(x: 0, y: 22, width: 360, height: 52))
        XCTAssertEqual(QuickTimeXSkin.clamp(hud.offsetBy(dx: 500, dy: 400), in: area), NSRect(x: 280, y: 308, width: 360, height: 52))
    }

    private final class Recorder: StreamPlayerControls {
        var steps: [Double] = []
        var channels: [Int: String] = [:], switched: [Int] = [], plays = 0
        func neighbourChannel(_ offset: Int) -> String? { channels[offset] }
        func switchChannel(_ offset: Int) { switched.append(offset) }
        func togglePlay() { plays += 1 }
        func stop() {}
        func seek(to seconds: Double) {}
        func step(_ seconds: Double) { steps.append(seconds) }
        func beginScan(direction: Int) {}
        func endScan() {}
        func setVolume(_ v: Float) {}
        func toggleMute() {}
        func toggleFullscreen() {}
        func zoomPlayer() {}
        func closePlayer() {}
        func minimizePlayer() {}
        func retry() {}
        func channelMenu() -> NSMenu { NSMenu() }
    }

    /// Dragging the controller by its background moves it, its buttons with it; a resize that would
    /// leave it off the film puts it home.
    func testQuickTimeXControllerCanBeDragged() throws {
        let skin = QuickTimeXSkin(media: NSView()), c = Recorder()
        skin.controls = c
        skin.frame = NSRect(x: 0, y: 0, width: 640, height: 360)
        skin.layout()
        var st = StreamPlayerState(); st.range = 0...100; st.time = 50
        skin.state = st
        let overlay = try XCTUnwrap(skin.subviews.last)
        func ev(_ t: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) -> NSEvent {
            NSEvent.mouseEvent(with: t, location: NSPoint(x: x, y: skin.bounds.height - y), modifierFlags: [], timestamp: 0,
                               windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        func click(_ x: CGFloat, _ y: CGFloat) { overlay.mouseDown(with: ev(.leftMouseDown, x, y)); overlay.mouseUp(with: ev(.leftMouseUp, x, y)) }
        // Home: 360 wide, centred, 18 above the bottom; Rewind 36 left of its middle on the first row.
        click(320 - 36, 290 + 19)
        XCTAssertEqual(c.steps, [-10])
        // Grab the background right of Fast Forward and pull it 200 up and 100 left.
        overlay.mouseDown(with: ev(.leftMouseDown, 400, 300))
        overlay.mouseDragged(with: ev(.leftMouseDragged, 300, 100))
        overlay.mouseUp(with: ev(.leftMouseUp, 300, 100))
        click(320 - 36, 290 + 19)
        XCTAssertEqual(c.steps, [-10], "Rewind has gone with it")
        click(220 - 36, 90 + 19)
        XCTAssertEqual(c.steps, [-10, -10])
        // Far up it stops under the title bar.
        overlay.mouseDown(with: ev(.leftMouseDown, 395, 140))
        overlay.mouseDragged(with: ev(.leftMouseDragged, 395, -400))
        overlay.mouseUp(with: ev(.leftMouseUp, 395, -400))
        click(220 - 36, 22 + 19)
        XCTAssertEqual(c.steps, [-10, -10, -10])
        // Shrinking the window so it would hang off the film puts it home.
        skin.frame.size = NSSize(width: 400, height: 360)
        skin.layout()
        overlay.mouseDown(with: ev(.leftMouseDown, 200 - 36, 290 + 19)); overlay.mouseUp(with: ev(.leftMouseUp, 200 - 36, 290 + 19))
        XCTAssertEqual(c.steps, [-10, -10, -10, -10])
    }

    /// Lastenheft 43's drafts: both 656 wide round a 640 × 360 picture; Vista 498 high with tabs
    /// above and the transport band below, Windows 7 395 high with the bar floating over the foot.
    func testWMP11And12MatchTheDrafts() {
        let vista = WMP11Skin(media: NSView())
        XCTAssertEqual(vista.frameSize(forMedia: NSSize(width: 640, height: 360)), NSSize(width: 656, height: 499))
        vista.frame = NSRect(x: 0, y: 0, width: 656, height: 499)
        vista.layout()
        XCTAssertEqual(vista.media.frame, NSRect(x: 8, y: 63, width: 640, height: 360))
        XCTAssertEqual(vista.transport.frame, NSRect(x: 7, y: 431, width: 642, height: 62), "the band never covers the picture")
        XCTAssertFalse(vista.media.frame.intersects(vista.transport.frame))

        let seven = WMP12Skin(media: NSView())
        XCTAssertEqual(seven.frameSize(forMedia: NSSize(width: 640, height: 360)), NSSize(width: 656, height: 396))
        seven.frame = NSRect(x: 0, y: 0, width: 656, height: 396)
        seven.layout()
        XCTAssertEqual(seven.media.frame, NSRect(x: 8, y: 30, width: 640, height: 360))
        XCTAssertEqual(seven.transport.frame, NSRect(x: 171, y: 323, width: 314, height: 62))
        XCTAssertTrue(seven.subviews.last === seven.transport, "the bar lies over the picture")
        seven.addSubview(seven.media)   // back from full screen
        XCTAssertTrue(seven.subviews.last === seven.transport)

        // 4:3 and 16:9 alike: the picture grows, the chrome keeps its size.
        for skin in [vista, seven] as [WMPAeroSkin] {
            let chrome = skin.frameSize(forMedia: .zero)
            XCTAssertEqual(skin.frameSize(forMedia: NSSize(width: 480, height: 360)), NSSize(width: 480 + chrome.width, height: 360 + chrome.height))
            skin.frame.size = skin.frameSize(forMedia: NSSize(width: 1280, height: 720))
            skin.layout()
            XCTAssertEqual(skin.media.frame.size, NSSize(width: 1280, height: 720))
            XCTAssertEqual(skin.transport.frame.height, 62)
        }
        // A web page keeps WMP 11's tabs but needs no transport.
        vista.state.isWeb = true
        vista.frame.size = NSSize(width: 656, height: 498)
        vista.layout()
        XCTAssertEqual(vista.media.frame, NSRect(x: 8, y: 63, width: 640, height: 498 - 63 - 6))
        XCTAssertTrue(vista.transport.isHidden)
    }

    /// The caption is the program windows' Aero bar (Maik): 30 high, three 29 × 19 buttons from the top, 6 in from the right.
    func testWMPCaptionMatchesTheProgramWindows() {
        XCTAssertEqual(WMPAeroSkin.titleH, 30)
        let f = WMPFrameView(frame: NSRect(x: 0, y: 0, width: 656, height: 499))
        XCTAssertEqual(f.rect(.close), NSRect(x: 656 - 6 - 29, y: 0, width: 29, height: 19))
        XCTAssertEqual(f.rect(.maximize), NSRect(x: 656 - 6 - 58, y: 0, width: 29, height: 19))
        XCTAssertEqual(f.rect(.minimize), NSRect(x: 656 - 6 - 87, y: 0, width: 29, height: 19))
    }

    /// Previous and next are channels, never ten-second steps, and greyed where the list has none.
    func testWMPPreviousAndNextAreChannels() {
        let skin = WMP12Skin(media: NSView()), c = Recorder()
        skin.controls = c
        skin.frame = NSRect(x: 0, y: 0, width: 656, height: 395)
        skin.layout()
        var st = StreamPlayerState(); st.range = 0...100; st.time = 50
        skin.state = st
        XCTAssertFalse(skin.transport.enabled(.previous)); XCTAssertFalse(skin.transport.enabled(.next))
        skin.transport.perform(.play)
        XCTAssertEqual(c.plays, 1)
        c.channels = [1: "Next TV"]
        XCTAssertFalse(skin.transport.enabled(.previous)); XCTAssertTrue(skin.transport.enabled(.next))
        skin.transport.perform(.next)
        XCTAssertEqual(c.switched, [1]); XCTAssertEqual(c.steps, [])
        XCTAssertTrue(skin.transport.parts.contains(.track), "a seekable stream gets its position slider")
        skin.state.range = nil
        XCTAssertFalse(skin.transport.parts.contains(.track), "live with nothing to seek has none")
    }

    /// Tab walks the enabled controls left to right and keeps WMP 12's bar up while one has focus.
    func testWMPTabWalksTheControls() {
        let skin = WMP12Skin(media: NSView()), c = Recorder()
        skin.controls = c
        var st = StreamPlayerState(); st.playing = true
        skin.state = st
        XCTAssertFalse(skin.keepShown, "playing undisturbed, the bar may fade")
        skin.transport.moveFocus(1)
        XCTAssertEqual(skin.transport.focus, .channels)
        XCTAssertTrue(skin.keepShown)
        skin.transport.moveFocus(1)
        XCTAssertEqual(skin.transport.focus, .play, "the greyed previous button is skipped")
        skin.transport.moveFocus(-1); skin.transport.moveFocus(-1)
        XCTAssertNil(skin.transport.focus, "back past the first control leaves the bar")
        skin.state.playing = false
        XCTAssertTrue(skin.keepShown, "paused, the controls stay")
    }

    func testWin95MarksAreThePreviousAndNextMarkStops() {
        let r = 0.0...100.0
        XCTAssertEqual(Win95MediaPlayerSkin.markJump(from: 50, marks: [], range: r, forward: false), 0)
        XCTAssertEqual(Win95MediaPlayerSkin.markJump(from: 50, marks: [], range: r, forward: true), 100)
        XCTAssertEqual(Win95MediaPlayerSkin.markJump(from: 50, marks: [20, 70], range: r, forward: false), 20)
        XCTAssertEqual(Win95MediaPlayerSkin.markJump(from: 50, marks: [20, 70], range: r, forward: true), 70)
        XCTAssertEqual(Win95MediaPlayerSkin.markJump(from: 70.3, marks: [20, 70], range: r, forward: true), 100, "standing on a mark goes on past it")
        XCTAssertEqual(Win95MediaPlayerSkin.markJump(from: 20.2, marks: [20, 70], range: r, forward: false), 0)
        XCTAssertEqual(Win95MediaPlayerSkin.markJump(from: 50, marks: [-5, 70], range: 10...100, forward: false), 10, "a mark the live window left behind is gone")
    }
}

/// Lastenheft 81, P2-03: green sizes the player to what plays and keeps it on the visible screen,
/// its top-left corner where it was where there is room.
final class TVZoomTests: XCTestCase {
    func testZoomedFrameStaysOnTheScreen() {
        let vf = NSRect(x: 0, y: 0, width: 1440, height: 875)
        XCTAssertEqual(TVBrowserWindow.clamped(NSRect(x: 100, y: 200, width: 640, height: 400), in: vf), NSRect(x: 100, y: 200, width: 640, height: 400))
        // Past the right and bottom edges: moved back in, the size kept.
        XCTAssertEqual(TVBrowserWindow.clamped(NSRect(x: 1000, y: -100, width: 640, height: 400), in: vf), NSRect(x: 800, y: 0, width: 640, height: 400))
        // Larger than the screen: the screen.
        XCTAssertEqual(TVBrowserWindow.clamped(NSRect(x: 0, y: 0, width: 2000, height: 1200), in: vf), vf)
    }
}
