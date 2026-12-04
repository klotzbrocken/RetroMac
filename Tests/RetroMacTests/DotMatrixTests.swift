import XCTest
import PDFKit
@testable import RetroMac

/// The nine-pin printout: dots where there is ink, none on white, the same every time.
final class DotMatrixTests: XCTestCase {
    /// A Letter page with 80 characters of text, umlauts, thin table lines and a grey wedge.
    static func samplePage() -> PDFDocument {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = CGContext(consumer: CGDataConsumer(data: data as CFMutableData)!, mediaBox: &box, nil)!
        ctx.beginPage(mediaBox: &box)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        let line = "Zwölf Boxkämpfer jagen Viktor quer über den großen Sylter Deich. 0123456789ÄÖÜ"
        (line as NSString).draw(at: NSPoint(x: 36, y: 720), withAttributes: [.font: NSFont(name: "Courier", size: 10)!])
        NSColor.black.setStroke()
        for i in 0...4 { NSBezierPath.strokeLine(from: NSPoint(x: 36, y: 600 - CGFloat(i) * 20), to: NSPoint(x: 400, y: 600 - CGFloat(i) * 20)) }
        for i in 0..<10 { NSColor(white: CGFloat(i) / 9, alpha: 1).setFill(); NSRect(x: 36 + CGFloat(i) * 36, y: 400, width: 36, height: 60).fill() }
        NSGraphicsContext.restoreGraphicsState()
        ctx.endPage(); ctx.closePDF()
        return PDFDocument(data: data as Data)!
    }

    func testGridSizeAndInkWhereThePageHasIt() throws {
        let page = try XCTUnwrap(Self.samplePage().page(at: 0))
        let d = DotMatrix.dots(for: page)
        XCTAssertEqual(d.w, 1224); XCTAssertEqual(d.h, 1584)                 // 8.5 × 11 inches at 144 dpi
        func ink(_ x0: Int, _ y0: Int, _ w: Int, _ h: Int) -> Double {
            var n = 0
            for y in y0..<(y0 + h) { for x in x0..<(x0 + w) where d.bits[y * d.w + x] { n += 1 } }
            return Double(n) / Double(w * h)
        }
        XCTAssertEqual(ink(900, 1400, 100, 100), 0, "white paper takes no dots")
        let wedgeTop = (792 - 460) * 2 + 10                                 // points to 144 dpi rows
        XCTAssertGreaterThan(ink(Int(36 * 2) + 4, wedgeTop, 60, 60), 0.9, "black is solid")
        let mid = ink(Int((36 + 4 * 36) * 2) + 4, wedgeTop, 60, 60)
        XCTAssertTrue((0.35...0.7).contains(mid), "mid grey is half struck, \(mid)")
    }

    func testPrintoutIsDeterministicAndKeepsPages() throws {
        let doc = Self.samplePage()
        let a = try XCTUnwrap(DotMatrix.render(doc.page(at: 0)!)), b = try XCTUnwrap(DotMatrix.render(doc.page(at: 0)!))
        XCTAssertEqual(a.width, 2448); XCTAssertEqual(a.height, 3168)
        XCTAssertEqual(a.dataProvider?.data as Data?, b.dataProvider?.data as Data?)
        let pdf = try XCTUnwrap(DotMatrix.printout(of: doc))
        let out = try XCTUnwrap(PDFDocument(data: pdf))
        XCTAssertEqual(out.pageCount, 1)
        XCTAssertEqual(out.page(at: 0)?.bounds(for: .mediaBox).size, CGSize(width: 612, height: 792))
    }

    func testBandsDiffer() {
        let inks = (0..<6).map { DotMatrix.jitter($0, 1) }
        XCTAssertGreaterThan(Set(inks).count, 3, "each pass has its own ink")
        XCTAssertEqual(DotMatrix.jitter(3, 1), DotMatrix.jitter(3, 1))
    }

    /// The sound follows the page: blank bands only feed the paper, printed ones take the head
    /// across just the struck columns; the WAV lasts as long as the animation.
    func testSoundFollowsThePrintedLines() throws {
        let w = 100, h = 24
        var bits = [Bool](repeating: false, count: w * h)
        for x in 10..<40 { bits[9 * w + x] = true }          // one line in the second band, columns 10…39
        let passes = DotMatrixSound.passes(w: w, h: h, bits: bits)
        XCTAssertEqual(passes.count, 3)
        XCTAssertNil(passes[0].span); XCTAssertNil(passes[2].span)
        XCTAssertEqual(passes[1].span, 10...39)
        let tl = DotMatrixSound.timeline(w: w, h: h, bits: bits)
        XCTAssertEqual(tl.duration, 3 * DotMatrixSound.lineFeed + 30 / DotMatrixSound.columnsPerSecond, accuracy: 1e-9)
        XCTAssertEqual(tl.bandEnds.count, 3)
        let wav = try XCTUnwrap(DotMatrixSound.wav(w: w, h: h, bits: bits))
        XCTAssertEqual(Double(wav.count - 44) / 2 / CrashSound.sampleRate, tl.duration + 0.3, accuracy: 0.01)
    }

    /// Audit 24 P2.9: a 36 × 48 inch plan goes onto the widest paper, not into half a gigabyte.
    func testAPosterIsFittedOntoTheWidestPaper() {
        let poster = CGRect(x: 0, y: 0, width: 36 * 72, height: 48 * 72)
        let k = DotMatrix.fit(poster)
        XCTAssertLessThanOrEqual(poster.width * k, DotMatrix.maxPage.width + 0.001)
        XCTAssertLessThanOrEqual(poster.height * k, DotMatrix.maxPage.height + 0.001)
        XCTAssertEqual(DotMatrix.fit(CGRect(x: 0, y: 0, width: 612, height: 792)), 1, "Letter stays as it is")
    }

    func testAnEmptyPrintoutIsAnError() {
        XCTAssertThrowsError(try DotMatrix.printout(of: PDFDocument()))
    }

    /// The first of several jobs stays under Earlier, and two of the same name are told apart.
    func testEarlierKeepsTheFirstAndTellsNamesApart() {
        let model = DotMatrixModel()
        func doc() -> PDFDocument { let d = PDFDocument(); d.insert(PDFPage(), at: 0); return d }
        let a = doc()
        model.load(a, name: "A")
        for i in 1...7 { model.load(doc(), name: i <= 2 ? "Same" : "Doc \(i)") }
        XCTAssertTrue(model.earlier.contains { $0.doc === a }, "A survives the seventh")
        let same = zip(model.earlier, model.earlierLabels).filter { $0.0.name == "Same" }.map(\.1)
        XCTAssertEqual(same.count, 2)
        XCTAssertEqual(Set(same).count, 2, "two jobs named alike get two labels")
        for _ in 0..<DotMatrixModel.keptEarlier { model.load(doc(), name: "More") }
        XCTAssertEqual(model.earlier.count, DotMatrixModel.keptEarlier)
    }
}
