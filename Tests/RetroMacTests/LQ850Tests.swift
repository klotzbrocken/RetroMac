import XCTest
import PDFKit
@testable import RetroMac

/// Lastenheft 61: the LQ-850's ON LINE pause, the queue while it is off line, the paper keys,
/// SelecType and the carriage's way.
final class LQ850Tests: XCTestCase {
    private var soundWas: Any?
    override func setUp() { soundWas = UserDefaults.standard.object(forKey: "dotMatrixSound") }
    override func tearDown() { UserDefaults.standard.set(soundWas, forKey: "dotMatrixSound") }

    private func doc(_ pages: Int = 1) -> PDFDocument {
        let d = PDFDocument()
        for i in 0..<pages { d.insert(PDFPage(), at: i) }
        return d
    }
    private func quiet() -> DotMatrixModel { let m = DotMatrixModel(); m.sound = false; return m }

    private func wait(_ what: String, _ ok: @escaping () -> Bool) {
        let e = expectation(description: what)
        let t = Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { t in if ok() { t.invalidate(); e.fulfill() } }
        wait(for: [e], timeout: 10); t.invalidate()
    }

    /// The head crosses each band's struck columns left to right on the sound's clock, and
    /// goes back to the next band's first column while the paper feeds.
    func testTheHeadFollowsTheStruckColumns() {
        let w = 100, h = 16
        var bits = [Bool](repeating: false, count: w * h)
        for x in 20...59 { bits[x] = true }            // band 1: columns 20…59
        for x in 50...79 { bits[8 * w + x] = true }    // band 2: columns 50…79
        let tl = DotMatrixSound.timeline(w: w, h: h, bits: bits)
        XCTAssertEqual(tl.head(at: 0), 0.2, accuracy: 0.001)
        let strike = 40 / DotMatrixSound.columnsPerSecond
        XCTAssertEqual(tl.head(at: strike), 0.59, accuracy: 0.001, "at the band's last column")
        XCTAssertEqual(tl.head(at: strike + DotMatrixSound.lineFeed * 0.999), 0.5, accuracy: 0.01, "back to the next band's first")
        XCTAssertEqual(tl.head(at: tl.duration), 0.79, accuracy: 0.001, "the last column at the end")
    }

    /// Off line, new jobs wait; ON LINE lets them in, in order.
    func testOffLineJobsWaitForOnLine() {
        let m = quiet()
        m.onLine()
        XCTAssertFalse(m.online)
        m.enqueue(doc(), name: "A", job: nil); m.enqueue(doc(), name: "B", job: nil)
        XCTAssertNil(m.doc); XCTAssertEqual(m.waiting.map(\.name), ["A", "B"])
        m.onLine()
        XCTAssertTrue(m.online); XCTAssertTrue(m.printing)
        XCTAssertEqual(m.name, "A"); XCTAssertEqual(m.waiting.map(\.name), ["B"])
        m.cancelAll()
    }

    /// ON LINE holds a job at a band's end; what comes meanwhile waits without replacing it,
    /// Stop off line leaves the queue standing, and ON LINE again goes on from the same place.
    func testOnLinePausesAndResumesTheSameJob() {
        let m = quiet()
        let a = doc(2)
        m.load(a, name: "A", print: true)
        wait("struck") { m.head != nil && m.elapsed > 0.1 }
        m.onLine()
        wait("held") { m.paused }
        let at = m.elapsed, printed = m.printed
        XCTAssertTrue(m.printing); XCTAssertFalse(m.online)
        m.enqueue(doc(), name: "B", job: nil)
        XCTAssertTrue(m.doc === a, "the page in the printer stays"); XCTAssertEqual(m.waiting.count, 1)
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(m.elapsed, at, "nothing moves while held"); XCTAssertEqual(m.printed, printed)
        m.onLine()
        XCTAssertFalse(m.paused); XCTAssertTrue(m.online)
        wait("on again") { m.elapsed > at + 0.1 }
        XCTAssertEqual(m.pageIndex, 0, "the same sheet, not a new start")
        m.onLine(); wait("held again") { m.paused }
        m.stop()
        XCTAssertFalse(m.printing); XCTAssertEqual(m.waiting.count, 1, "stopped off line, the next job still waits")
        m.cancelAll()
    }

    /// The paper keys work off line only; a single sheet goes out, the web to the next sheet.
    func testThePaperKeys() {
        let m = quiet()
        m.lineFeed()
        XCTAssertEqual(m.fed, 0); XCTAssertNotNil(m.notice, "on line it says why not")
        m.onLine()
        m.lineFeed(); m.lineFeed()
        XCTAssertEqual(m.fed, 2.0 / 6, accuracy: 0.0001)
        m.formFeed()
        XCTAssertEqual(m.fed, 11, accuracy: 0.0001, "continuous paper: on to the next sheet's edge")
        XCTAssertTrue(m.paperIn)
        m.setPerforation(false)
        m.formFeed()
        XCTAssertFalse(m.paperIn, "a single sheet goes out")
        m.onLine()
        XCTAssertFalse(m.online, "no paper: ON LINE stays off"); XCTAssertNotNil(m.notice)
        m.loadEject()
        XCTAssertTrue(m.paperIn); XCTAssertEqual(m.fed, 0)
        m.turn(-1); XCTAssertEqual(m.fed, 0, "the knob does not pull a blank sheet back")
        m.turn(0.5); XCTAssertEqual(m.fed, 0.5, accuracy: 0.0001)
        m.setPerforation(true)
    }

    /// FONT skips the empty slots, CONDENSED only goes with 10 and 12 CPI, and the test page is one page.
    func testSelecType() {
        var s = SelecType()
        XCTAssertEqual(s.face, .roman); XCTAssertEqual(s.cpi, 10)
        s.nextFace(); s.nextFace(); XCTAssertEqual(s.face, .draft, "SANS SERIF, then round past SLOT A and B")
        s.condensed = true; XCTAssertEqual(s.cpi ?? 0, 17.14, accuracy: 0.01)
        s.nextPitch(); XCTAssertEqual(s.cpi, 20)
        s.nextPitch(); XCTAssertEqual(s.pitch, .cpi15); XCTAssertFalse(s.condensed, "15 CPI drops condensed")
        s.nextPitch(); XCTAssertNil(s.cpi, "PS is proportional")
        XCTAssertEqual(s.page().pageCount, 1)
        XCTAssertGreaterThan(s.probe().size.width, 0)
    }

    /// Revision 2: the key pointed at is read out with its state, and pointing at another key
    /// clears what the last one could not do.
    func testThePointedKeyIsReadOut() {
        let m = quiet()
        XCTAssertNil(m.readout())
        m.point("FONT")
        XCTAssertEqual(m.readout()?.value, m.selecType.face.rawValue)
        XCTAssertTrue(m.readout()?.title.hasPrefix("FONT") == true)
        m.notice = "x"
        m.point("FONT"); XCTAssertEqual(m.notice, "x")
        m.point("PITCH"); XCTAssertNil(m.notice)
        m.point(nil); XCTAssertNil(m.readout())
        XCTAssertNil(m.readout("MULTI-PART"))
    }
}
