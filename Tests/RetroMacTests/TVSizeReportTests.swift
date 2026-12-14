import XCTest
@testable import RetroMac

/// Audit 68 P2-07: a late size report from the previous station leaves the next one alone.
final class TVSizeReportTests: XCTestCase {
    func testStaleSizeReportIsDropped() {
        let tv = TVBrowserWindow()
        tv.videoSizeReported(NSSize(width: 4, height: 3), generation: tv.openGeneration - 1)
        XCTAssertNil(tv.videoSize)
        tv.videoSizeReported(NSSize(width: 16, height: 9), generation: tv.openGeneration)
        XCTAssertEqual(tv.videoSize, NSSize(width: 16, height: 9))
    }
}
