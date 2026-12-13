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
        XCTAssertLessThanOrEqual(ram.entries.map(\.kib).reduce(0, +), ram.budget)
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

    /// H06/H09: the Settings preview's disk lights its own case and leaves the session's tray alone;
    /// stopping it puts out both lights and the progress.
    func testPreviewDiskIsItsOwn() {
        let demo = P120Demo.shared
        var tray = 0
        let o = NotificationCenter.default.addObserver(forName: P120.changed, object: nil, queue: nil) { _ in tray += 1 }
        defer { NotificationCenter.default.removeObserver(o); demo.stop() }
        demo.start()
        XCTAssertTrue(demo.running)
        demo.disk.access(seeks: 1, over: 0)
        let lit = expectation(description: "lit")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { XCTAssertTrue(demo.hdd); lit.fulfill() }
        wait(for: [lit], timeout: 1)
        demo.stop()
        XCTAssertFalse(demo.running); XCTAssertFalse(demo.hdd); XCTAssertFalse(demo.disk.lit)
        XCTAssertEqual(demo.progress, 0)
        XCTAssertEqual(tray, 0, "the tray's disk heard nothing")
    }

    /// The chosen PC: unknown or missing parts are the Pentium 120's; slower parts wait longer.
    func testChosenPC() {
        let standard = Win95PC([:])
        XCTAssertEqual(standard.summary, "16 MB RAM, 1.08 GB IDE, S3 Trio64, 256 colors, 15\u{2033} Trinitron")
        XCTAssertEqual(standard.osStart, 19, accuracy: 1e-9)
        XCTAssertEqual(Win95PC(["cpu": "nonsense", "ram": "12"]), standard)
        let slow = Win95PC(["cpu": "486dx4", "ram": "8", "disk": "540", "gpu": "vga"])
        XCTAssertGreaterThan(slow.osStart, standard.osStart)
        XCTAssertEqual(slow.cacheKiB, 1024)
        XCTAssertEqual(slow.gpu.colors, 16)
        XCTAssertLessThan(Win95PC(["cpu": "p2-233", "ram": "64"]).osStart, standard.osStart)
    }

    /// The whole screen at 256 colours: Windows' own grey stays itself, a colour between goes to
    /// the nearest (never the cream), and the halftone palette is 16 fixed colours and the 216 of the cube.
    func testScreenPalette() {
        XCTAssertEqual(ScreenColors.halftone.count, 232)
        let lut = ScreenColors.lut(ScreenColors.halftone), n = ScreenColors.size
        func at(_ r: Int, _ g: Int, _ b: Int) -> UInt32 {
            let cell = { (v: Int) in Int((Double(v) / 255 * Double(n - 1)).rounded()) }
            let i = ((cell(b) * n + cell(g)) * n + cell(r)) * 4
            return UInt32(lut[i]) << 16 | UInt32(lut[i + 1]) << 8 | UInt32(lut[i + 2])
        }
        XCTAssertEqual(at(0xC0, 0xC0, 0xC0), 0xC0C0C0)
        XCTAssertEqual(at(0, 0, 0x80), 0x000080)
        XCTAssertEqual(at(250, 250, 250), 0xFFFFFF)
        XCTAssertEqual(at(0xEC, 0xEC, 0xEC), 0xFFFFFF)
        XCTAssertTrue(ScreenColors.halftone.contains(at(90, 160, 40)))
    }

    /// M01: the degauss is a short sound that dies away, not a five-second loop.
    func testDegaussDiesAway() {
        let b = P120.degauss, n = Int(b.frameLength), out = b.floatChannelData![0]
        XCTAssertLessThan(Double(n) / SoundEngine.sampleRate, 2)
        let head = (0..<n / 4).map { abs(out[$0]) }.max()!, tail = (n * 9 / 10..<n).map { abs(out[$0]) }.max()!
        XCTAssertGreaterThan(head, 0.1)
        XCTAssertLessThanOrEqual(head, 1)
        XCTAssertLessThan(tail, head / 20)
    }
}
