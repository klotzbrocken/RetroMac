import XCTest
@testable import RetroMac

/// Audit 46: a private channel's address never reaches the log whole.
final class TVLogSafeTests: XCTestCase {
    func testOnlySchemeAndHostAreLogged() throws {
        let url = try XCTUnwrap(URL(string: "https://user:SECRETPW@tv.example.org/live/SECRETPATH.m3u8?token=SECRETTOKEN"))
        let line = TVBrowserWindow.logSafe(url)
        XCTAssertEqual(line, "https://tv.example.org/…")
        XCTAssertFalse(line.contains("SECRET"))
    }
}
