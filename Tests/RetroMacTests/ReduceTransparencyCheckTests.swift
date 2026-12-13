import XCTest
@testable import RetroMac

final class ReduceTransparencyCheckTests: XCTestCase {
    private func run(_ reads: [(Bool, String?)], tries: Int) -> (refused: Bool, reads: Int) {
        var count = 0, refused = false
        let done = expectation(description: "settled")
        SystemTweaksAdapter.verifyReduceTransparency(tries: tries, read: {
            defer { count += 1 }
            let r = reads[min(count, reads.count - 1)]
            if count >= tries || r.0 == false || r.1 == "1" { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { done.fulfill() } }
            return (r.0, r.1)
        }, refused: { refused = true })
        wait(for: [done], timeout: 5)
        return (refused, count)
    }

    func testTakenAtOnceAsksNothing() {
        XCTAssertEqual(run([(true, "1")], tries: 3).refused, false)
    }

    func testTakenOnRetryAsksNothing() {
        let r = run([(true, "0"), (true, "1")], tries: 3)
        XCTAssertFalse(r.refused); XCTAssertEqual(r.reads, 2)
    }

    func testRefusedAfterAllTriesOffersTheSwitch() {
        let r = run([(true, "0")], tries: 2)
        XCTAssertTrue(r.refused); XCTAssertEqual(r.reads, 3)
    }

    func testNoLongerWantedAsksNothing() {
        XCTAssertFalse(run([(true, "0"), (false, "0")], tries: 3).refused)
    }
}
