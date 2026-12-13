import XCTest
@testable import RetroMac

final class NotchHiderTests: XCTestCase {
    private func m(_ w: Int, _ h: Int, pw: Int? = nil, rate: Double = 120) -> NotchHider.Mode {
        .init(width: w, height: h, pixelWidth: pw ?? w * 2, pixelHeight: h * 2, rate: rate)
    }

    func testTheTwinBelowTheNotchIsChosen() {
        let current = m(1512, 982)
        let modes = [m(1512, 982), m(1512, 945), m(1512, 900), m(1800, 1169), m(1512, 945, rate: 60), m(1512, 945, pw: 1512)]
        XCTAssertEqual(NotchHider.below(current, notch: 37, in: modes), m(1512, 945))
    }

    func testNoTwinMeansNothing() {
        // Only something that shares the width, far more than a notch shorter.
        XCTAssertNil(NotchHider.below(m(1512, 982), notch: 37, in: [m(1512, 982), m(1512, 850)]))
    }

    func testARecordComesBack() {
        let mode = m(1280, 800, rate: 59.94)
        XCTAssertEqual(NotchHider.Mode(record: mode.record), mode)
        XCTAssertNil(NotchHider.Mode(record: [1, 2]))
    }
}
