import XCTest
@testable import RetroMac

/// Lastenheft Stream-Player: the theme players, which theme gets which, and the Windows 95
/// Media Player's geometry against its capture (laufzeit/win95-film.png, 400 × 119).
final class StreamPlayerTests: XCTestCase {
    func testOnlyThemesWithAPlayerGetOne() {
        XCTAssertTrue(StreamPlayerSkinView.type(forThemeID: "com.retromac.microsoft.windows95") == Win95MediaPlayerSkin.self)
        XCTAssertTrue(StreamPlayerSkinView.type(forThemeID: "com.retromac.microsoft.windows98") == WMP64Skin.self)
        XCTAssertTrue(StreamPlayerSkinView.type(forThemeID: "com.retromac.microsoft.windowsxp") == WMP8Skin.self)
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
}
