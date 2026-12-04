import XCTest
@testable import RetroMac

/// The floppy's pace: a full disk takes the better part of a minute to write, less to read, and
/// Cancel ends the wait at once.
final class FloppyPaceTests: XCTestCase {
    func testAFullDiskTakesAboutAMinuteToWriteAndLessToRead() {
        let write = FloppyPace.seconds(bytes: 1_457_664, files: 1, write: true)
        let read = FloppyPace.seconds(bytes: 1_457_664, files: 1, write: false)
        XCTAssert((45...60).contains(write), "\(write)")
        XCTAssert(read < write && read > 25, "\(read)")
        XCTAssertEqual(FloppyPace.seconds(bytes: 0, files: 10, write: true), 1.5, accuracy: 0.001)   // a seek per file
    }

    func testCancelEndsTheWait() {
        let c = OperationControl(); c.cancel()
        let file = (url: URL(fileURLWithPath: "/tmp/x"), size: Int64(1_000_000))
        let start = Date()
        XCTAssertFalse(FloppyPace.wait([file], write: true, control: c) { _ in })
        XCTAssertLessThan(Date().timeIntervalSince(start), 1)
        XCTAssertTrue(FloppyPace.wait([], write: true, control: OperationControl()) { _ in })
        FloppyPace.enabled = false
        XCTAssertTrue(FloppyPace.wait([file], write: true, control: OperationControl()) { _ in })   // the tests' switch
        FloppyPace.enabled = true
    }
}
