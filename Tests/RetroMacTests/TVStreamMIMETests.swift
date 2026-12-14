import XCTest
@testable import RetroMac

/// Audit 68 P2-06: a station without a media extension is told apart by its response type.
final class TVStreamMIMETests: XCTestCase {
    func testAudioVideoAndHLSGoToTheStreamPath() {
        for mime in ["audio/mpeg", "audio/aacp", "AUDIO/OGG", "video/mp4", "application/vnd.apple.mpegurl", "application/x-mpegURL"] {
            XCTAssertTrue(TVBrowserWindow.isStreamMIME(mime), mime)
        }
        for mime in [nil, "text/html", "application/json", "audio/x-scpls"] {
            XCTAssertFalse(TVBrowserWindow.isStreamMIME(mime), mime ?? "nil")
        }
    }
}
