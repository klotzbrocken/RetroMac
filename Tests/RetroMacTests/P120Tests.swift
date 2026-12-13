import XCTest
@testable import RetroMac

/// Lastenheft 63: the Pentium 120 profile's memory and disk.
final class P120Tests: XCTestCase {
    /// R05 / A08: 8 MB for what was opened, the longest unused going first.
    func testRAMDropsTheLongestUnused() {
        var ram = VirtualRAM()
        for i in 0..<33 { ram.insert("dir:\(i)", kib: 256) }
        XCTAssertFalse(ram.touch("dir:0"), "the first folder of 33 is out")
        XCTAssertTrue(ram.touch("dir:32"), "the last one is warm")
        XCTAssertLessThanOrEqual(ram.entries.map(\.kib).reduce(0, +), VirtualRAM.budget)
        XCTAssertTrue(ram.touch("dir:1"))
        ram.insert("notepad", kib: 1024)
        XCTAssertTrue(ram.touch("dir:1"), "touched last, it stays when Notepad comes in")
        XCTAssertFalse(ram.touch("dir:2"))
    }

    /// R03: the wait counts from the action, so slow data gets no second wait on top.
    func testWaitCountsFromTheAction() {
        let w = P120.Wait(session: 0, start: 100, due: 0.3, key: "dir:/x", cold: true)
        XCTAssertEqual(w.remaining(at: 100.1), 0.2, accuracy: 1e-9)
        XCTAssertEqual(w.remaining(at: 100.6), 0)
    }

    /// R07: one access lights the disk for at least 45 ms, then it goes out by itself.
    func testDiskLightGoesOut() {
        let disk = VirtualIDE()
        disk.access(seeks: 1, over: 0)
        let lit = expectation(description: "lit")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { XCTAssertTrue(disk.lit); lit.fulfill() }
        let out = expectation(description: "out")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { XCTAssertFalse(disk.lit); out.fulfill() }
        wait(for: [lit, out], timeout: 1)
    }
}
