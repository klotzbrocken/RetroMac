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

/// Remote Play's fetcher asks for https where a station gives http, as ATS would refuse it.
final class TVCastFetcherSecureTests: XCTestCase {
    func testHttpGoesAsHttps() {
        XCTAssertEqual(TVCastFetcher.secure(URL(string: "http://stream.mediawork.cz/a/b.m3u8")!).absoluteString, "https://stream.mediawork.cz/a/b.m3u8")
        XCTAssertEqual(TVCastFetcher.secure(URL(string: "http://x.test:80/a.ts")!).absoluteString, "https://x.test/a.ts")
        XCTAssertEqual(TVCastFetcher.secure(URL(string: "https://x.test/a.ts")!).absoluteString, "https://x.test/a.ts")
    }
}
