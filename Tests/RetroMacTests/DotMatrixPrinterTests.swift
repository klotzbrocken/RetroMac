import XCTest
import PDFKit
@testable import RetroMac

final class DotMatrixPrinterTests: XCTestCase {
    func testIPPRoundTripKeepsGroupsValuesAndData() {
        var m = IPP.Message(code: 0x0002, id: 7)
        m.groups = [(IPP.operationGroup, [.init(IPP.charset, "attributes-charset", [IPP.text("utf-8")]),
                                          .init(IPP.keyword, "requested-attributes", [IPP.text("all"), IPP.text("media-col-database")])]),
                    (IPP.printerGroup, [IPP.Attribute(collections: "media-col-default", [DotMatrixPrinter.mediaCol((21000, 29700))])])]
        m.data = Data("%PDF-1.4".utf8)
        let d = IPP.Message.decode(m.encode())
        XCTAssertEqual(d?.code, 2); XCTAssertEqual(d?.id, 7)
        XCTAssertEqual(d?.groups.first?.1[1].values.count, 2, "a nameless value belongs to the attribute before")
        XCTAssertEqual(d?.operation["attributes-charset"].flatMap(IPP.string), "utf-8")
        XCTAssertEqual(d?.data, Data("%PDF-1.4".utf8))
    }

    func testHTTPWaitsForTheBodyAndReadsChunks() {
        let head = "POST /ipp/print HTTP/1.1\r\nContent-Length: 4\r\nExpect: 100-continue\r\n\r\n"
        XCTAssertEqual(HTTP.parse(Data(head.utf8)), .incomplete(wantsContinue: true))
        XCTAssertEqual(HTTP.parse(Data((head + "abcd").utf8)), .request(method: "POST", body: Data("abcd".utf8), used: head.utf8.count + 4))
        let chunked = "POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n3\r\nabc\r\n2\r\nde\r\n0\r\n\r\n"
        XCTAssertEqual(HTTP.parse(Data(chunked.utf8)), .request(method: "POST", body: Data("abcde".utf8), used: chunked.utf8.count))
        XCTAssertEqual(HTTP.parse(Data(chunked.dropLast(2).utf8)), .incomplete(wantsContinue: false))
    }

    func testAppleRasterBecomesAPage() throws {
        // One 4×2 grey page at 72 dpi: row 1 black ×4 (run), row 2 repeated from a literal pair then white.
        var d = Data("UNIRAST\0".utf8) + IPP.int32(1)
        var header = [UInt8](repeating: 0, count: 32)
        header[0] = 8; header[1] = 1
        header.replaceSubrange(12..<16, with: [0, 0, 0, 4]); header.replaceSubrange(16..<20, with: [0, 0, 0, 2]); header.replaceSubrange(20..<24, with: [0, 0, 0, 72])
        d.append(contentsOf: header)
        d.append(contentsOf: [0, 3, 0x00])                  // one row: 4 × black
        d.append(contentsOf: [0, 0xFF, 0x10, 0x20, 0x80])  // one row: literal 2, rest white
        let doc = try XCTUnwrap(DotMatrixPrinter.document(d))
        XCTAssertEqual(doc.pageCount, 1)
        XCTAssertEqual(doc.page(at: 0)?.bounds(for: .mediaBox).size, CGSize(width: 4, height: 2))
    }

    /// The printer on the loopback, unannounced: its attributes, then jobs that stay open until the
    /// window says they are out, a cancel that reaches the window, and unreadable data refused.
    func testPrinterKeepsJobsOpenUntilTheyAreOut() throws {
        let printer = DotMatrixPrinter()
        defer { printer.stop() }
        let ready = expectation(description: "ready")
        var port: UInt16 = 0
        printer.start(announce: false) { port = $0; ready.fulfill() }
        wait(for: [ready], timeout: 5)
        var received: [(String, Int)] = [], cancelled: [Int] = []
        let two = expectation(description: "two jobs"); two.expectedFulfillmentCount = 2
        printer.onJob = { doc, name, id in XCTAssertEqual(doc.pageCount, 1); received.append((name, id)); two.fulfill() }
        let cancelSeen = expectation(description: "cancel")
        printer.onCancel = { cancelled.append($0); cancelSeen.fulfill() }

        func post(_ m: IPP.Message) throws -> IPP.Message {
            var r = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/ipp/print")!)
            r.httpMethod = "POST"; r.httpBody = m.encode(); r.setValue("application/ipp", forHTTPHeaderField: "Content-Type")
            var out: Data?
            let done = expectation(description: "post")
            URLSession.shared.dataTask(with: r) { d, _, _ in out = d; done.fulfill() }.resume()
            wait(for: [done], timeout: 5)
            return try XCTUnwrap(out.flatMap(IPP.Message.decode))
        }
        func op(_ code: UInt16, _ id: UInt32, _ attrs: [IPP.Attribute] = []) -> IPP.Message {
            var m = IPP.Message(code: code, id: id); m.groups = [(IPP.operationGroup, attrs)]; return m
        }
        func state(_ m: IPP.Message) -> Int? {
            m.groups.first { $0.0 == IPP.jobGroup }?.1.first { $0.name == "job-state" }?.values.first.flatMap(IPP.int)
        }
        func jobID(_ id: Int) -> IPP.Attribute { .init(IPP.integer, "job-id", [IPP.int32(Int32(id))]) }

        let attrs = try post(op(0x000B, 1))
        XCTAssertEqual(attrs.code, 0)
        let printerGroup = attrs.groups.first { $0.0 == IPP.printerGroup }?.1 ?? []
        XCTAssertEqual(printerGroup.first { $0.name == "printer-name" }?.values.first.flatMap(IPP.string), DotMatrixPrinter.name)
        XCTAssertTrue(printerGroup.contains { $0.name == "urf-supported" }, "AirPrint lists only printers that speak URF")

        let img = NSImage(size: NSSize(width: 612, height: 792), flipped: false) { r in NSColor.black.setFill(); r.insetBy(dx: 100, dy: 100).fill(); return true }
        let pdf = PDFDocument(); pdf.insert(try XCTUnwrap(PDFPage(image: img)), at: 0)
        let data = try XCTUnwrap(pdf.dataRepresentation())
        for name in ["Letter", "Memo"] {
            var print = op(0x0002, 2, [.init(IPP.name, "job-name", [IPP.text(name)])])
            print.data = data
            let r = try post(print)
            XCTAssertEqual(r.code, 0); XCTAssertEqual(state(r), 5, "printing until the window says it is out")
        }
        wait(for: [two], timeout: 5)
        XCTAssertEqual(received.map(\.0), ["Letter", "Memo"])
        let (first, second) = (received[0].1, received[1].1)

        // Both open in Get-Jobs; the first comes out, the second is cancelled from the print queue.
        let open = try post(op(0x000A, 3))
        XCTAssertEqual(open.groups.filter { $0.0 == IPP.jobGroup }.count, 2)
        printer.setState(first, 9)
        XCTAssertEqual(state(try post(op(0x0009, 4, [jobID(first)]))), 9)
        XCTAssertEqual(try post(op(0x0008, 5, [jobID(second)])).code, 0)
        wait(for: [cancelSeen], timeout: 5)
        XCTAssertEqual(cancelled, [second])
        XCTAssertEqual(state(try post(op(0x0009, 6, [jobID(second)]))), 7)
        XCTAssertEqual(try post(op(0x0008, 7, [jobID(first)])).code, 0x040C, "a job already out can't be cancelled")
        XCTAssertEqual(try post(op(0x000A, 8)).groups.filter { $0.0 == IPP.jobGroup }.count, 0)

        // Data that is no document: refused, the job aborted.
        var junk = op(0x0002, 9, [.init(IPP.name, "job-name", [IPP.text("Junk")])])
        junk.data = Data("not a document".utf8)
        let r = try post(junk)
        XCTAssertEqual(r.code, 0x040A); XCTAssertEqual(state(r), 8)
    }
}
