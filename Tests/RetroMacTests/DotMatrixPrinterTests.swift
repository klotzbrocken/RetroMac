import XCTest
import PDFKit
import Network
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

    /// Everything a reader says about `text`, given in pieces of `step` bytes.
    private func read(_ text: String, step: Int = .max, maxBody: Int = HTTPReader.maxBody) -> [HTTPReader.Event] {
        var http = HTTPReader(maxBody: maxBody), out: [HTTPReader.Event] = [], rest = Data(text.utf8)[...]
        while !rest.isEmpty {
            http.append(Data(rest.prefix(step))); rest = rest.dropFirst(step)
            events: while true {
                let e = http.next()
                switch e {
                case .more: if rest.isEmpty || e == .more(wantsContinue: true) && !out.contains(e) { out.append(e) }; break events
                case .refused: out.append(e); return out
                case .request: out.append(e)
                }
            }
        }
        return out
    }

    /// Lastenheft 51, B1: each length has one fixed outcome, and only a whole request is handed on.
    func testHTTPLengthsAreCheckedBeforeTheyCount() {
        func fixed(_ lines: String, _ body: String = "") -> [HTTPReader.Event] { read("POST / HTTP/1.1\r\n\(lines)\r\n\r\n\(body)", maxBody: 8) }
        func chunked(_ body: String) -> [HTTPReader.Event] { fixed("Transfer-Encoding: chunked", body) }
        func got(_ body: String) -> [HTTPReader.Event] { [.request(method: "POST", body: Data(body.utf8)), .more(wantsContinue: false)] }
        let wait = [HTTPReader.Event.more(wantsContinue: false)], bad = [HTTPReader.Event.refused(400)], large = [HTTPReader.Event.refused(413)]

        XCTAssertEqual(fixed("Host: x"), got("")); XCTAssertEqual(fixed("Content-Length: 0"), got(""))
        XCTAssertEqual(fixed("Content-Length: 8", "abcdefgh"), got("abcdefgh")); XCTAssertEqual(fixed("Content-Length: 8", "abc"), wait)
        XCTAssertEqual(fixed("Content-Length: 4\r\nExpect: 100-continue"), [.more(wantsContinue: true)])
        XCTAssertEqual(fixed("Content-Length: 3\r\nContent-Length: 3", "abc"), got("abc"))
        for n in ["", "-1", "+1", "four", "4x", "0x4", "1.5", "\u{0664}", "3, 4", "3\r\nContent-Length: 4"] { XCTAssertEqual(fixed("Content-Length: \(n)", "abcd"), bad, n) }
        for n in ["9", "\(Int.max)", "9223372036854775808", String(repeating: "9", count: 400)] { XCTAssertEqual(fixed("Content-Length: \(n)"), large, n) }
        for h in ["Content-Length : 3", "nonsense", "Transfer-Encoding: gzip, chunked", "Content-Length: 3\r\nTransfer-Encoding: chunked"] { XCTAssertEqual(fixed(h, "0\r\n\r\n"), bad, h) }

        XCTAssertEqual(chunked("0\r\n\r\n"), got("")); XCTAssertEqual(chunked("3;x=y\r\nabc\r\nA"), wait)
        XCTAssertEqual(chunked("3\r\nabc\r\n5\r\ndefgh\r\n0\r\nTrailer: t\r\n\r\n"), got("abcdefgh"))
        for n in ["", "-1", "+1", "g", "0x1", "1 1"] { XCTAssertEqual(chunked("\(n)\r\na\r\n"), bad, n) }
        for n in ["9", "7fffffffffffffff", "8000000000000000", "fffffffffffffffffff"] { XCTAssertEqual(chunked("\(n)\r\n"), large, n) }
        XCTAssertEqual(chunked("3\r\nabcd\r\n"), bad, "the chunk is longer than it said")
        XCTAssertEqual(chunked(String(repeating: "1\r\na\r\n", count: 8) + "0\r\n\r\n"), got("aaaaaaaa"))
        XCTAssertEqual(chunked(String(repeating: "1\r\na\r\n", count: 9)), large, "the sum counts")

        let endless = String(repeating: "x", count: HTTPReader.maxHeader + 10)
        XCTAssertEqual(read(endless), bad); XCTAssertEqual(chunked(endless), bad); XCTAssertEqual(chunked("0\r\n" + endless), bad)
        XCTAssertEqual(chunked("0\r\n" + String(repeating: "a: b\r\n", count: HTTPReader.maxHeader / 4)), bad)
    }

    /// B2: cut anywhere, also within a size line, requests come out whole, once and in order.
    func testHTTPComesOutTheSameHoweverItIsCut() {
        let text = "POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n00c\r\nabcdefghijkl\r\n2\r\nmn\r\n0\r\n\r\n"
            + "POST / HTTP/1.1\r\ncontent-length: 2\r\n\r\nxyGET / HTTP/1.1\r\n\r\n"
        for step in 1...text.utf8.count {
            XCTAssertEqual(read(text, step: step), [.request(method: "POST", body: Data("abcdefghijklmn".utf8)), .request(method: "POST", body: Data("xy".utf8)),
                                                    .request(method: "GET", body: Data()), .more(wantsContinue: false)], "\(step)")
        }
    }

    /// A raster page whose sides overflow when multiplied is no page.
    func testAppleRasterWithImpossibleSidesIsRefused() {
        var header = [UInt8](repeating: 0, count: 32); header[0] = 8
        for side in [UInt8(0xFF), 0x7F] {
            header.replaceSubrange(12..<20, with: [side, 0xFF, 0xFF, 0xFF, side, 0xFF, 0xFF, 0xFF])
            XCTAssertNil(DotMatrixPrinter.document(Data("UNIRAST\0".utf8) + IPP.int32(1) + Data(header) + Data([0, 0x80])))
        }
    }

    /// B2 and B3 over the real connection: a job in pieces, one that breaks off, ones refused for
    /// their length, one just under the limit and one over it in permitted chunks; then an ordinary PDF.
    func testBadAndHugeJobsDontDisturbTheOthers() throws {
        let printer = DotMatrixPrinter()
        defer { printer.stop() }
        var port: UInt16 = 0, received: [(String, Int)] = []
        let ready = expectation(description: "ready")
        printer.start(announce: false) { port = $0; ready.fulfill() }
        wait(for: [ready], timeout: 5)
        printer.onJob = { doc, name, _ in received.append((name, doc.pageCount)) }

        func pdf(_ pages: Int) throws -> Data {
            let doc = PDFDocument(), img = NSImage(size: NSSize(width: 100, height: 100), flipped: false) { $0.fill(); return true }
            for i in 0..<pages { doc.insert(try XCTUnwrap(PDFPage(image: img)), at: i) }
            return try XCTUnwrap(doc.dataRepresentation())
        }
        func job(_ name: String, _ data: Data) -> Data {
            var m = IPP.Message(code: 0x0002, id: 1)
            m.groups = [(IPP.operationGroup, [.init(IPP.name, "job-name", [IPP.text(name)])])]; m.data = data
            return m.encode()
        }
        /// Sends the pieces on a connection of their own and returns the status line, nil when none came.
        func send(_ pieces: [Data], pause: Bool = false, hangUp: Bool = false) -> String? {
            let c = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!, using: .tcp), answered = expectation(description: "answer")
            var status: String?
            c.start(queue: .global())
            func push(_ rest: ArraySlice<Data>) {
                guard let first = rest.first else { if hangUp { c.cancel(); answered.fulfill() }; return }
                c.send(content: first, completion: .contentProcessed { error in
                    guard error == nil else { return }
                    DispatchQueue.global().asyncAfter(deadline: .now() + (pause ? 0.03 : 0)) { push(rest.dropFirst()) }
                })
            }
            push(pieces[...])
            if !hangUp {
                c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { d, _, _, _ in
                    status = d.map { String(decoding: $0, as: UTF8.self).components(separatedBy: "\r\n")[0] }; answered.fulfill()
                }
            }
            wait(for: [answered], timeout: 120)
            c.cancel()
            return status
        }
        let head = { (lines: String) in Data("POST /ipp/print HTTP/1.1\r\n\(lines)\r\n\r\n".utf8) }
        let chunked = head("Transfer-Encoding: chunked"), end = Data("0\r\n\r\n".utf8)
        func chunk(_ d: Data) -> Data { Data((String(d.count, radix: 16) + "\r\n").utf8) + d + Data("\r\n".utf8) }

        let three = job("Three", try pdf(3)), size = Data((String(three.count, radix: 16) + "\r\n").utf8)
        XCTAssertEqual(send([chunked, size.prefix(2), size.dropFirst(2) + three.prefix(500), three.dropFirst(500).prefix(700), three.dropFirst(1200) + Data("\r".utf8), Data("\n".utf8) + end], pause: true), "HTTP/1.1 200 OK")
        XCTAssertNil(send([head("Content-Length: \(three.count)"), three.prefix(900)], hangUp: true))
        for n in ["-5", "9223372036854775807", "99999999999999999999", "abc"] {
            XCTAssertTrue(send([head("Content-Length: \(n)")])?.contains(" 4") == true, n)
            XCTAssertTrue(send([chunked, Data("\(n == "abc" ? "xyz" : n)\r\n".utf8)])?.contains(" 4") == true, n)
        }
        // A PDF may carry anything before its closing lines: blanks fill it up to the limit.
        let small = try pdf(2), filler = Data(repeating: 0x20, count: 1 << 20), frame = job("Large", small).count
        var pieces = [head("Content-Length: \(HTTPReader.maxBody)"), job("Large", small)]
        let fill = HTTPReader.maxBody - frame
        pieces += Array(repeating: filler, count: fill >> 20) + [filler.prefix(fill & (1 << 20 - 1))]
        XCTAssertEqual(send(pieces), "HTTP/1.1 200 OK")
        let over = [chunked, chunk(job("Over", small))] + Array(repeating: chunk(filler), count: 256)
        XCTAssertNotEqual(send(over), "HTTP/1.1 200 OK")
        let plain = job("After", try pdf(1))
        XCTAssertEqual(send([head("Content-Length: \(plain.count)") + plain]), "HTTP/1.1 200 OK")
        let settled = expectation(description: "settled"); DispatchQueue.main.async { settled.fulfill() }
        wait(for: [settled], timeout: 5)
        XCTAssertEqual(received.map { "\($0.0) \($0.1)" }, ["Three 3", "Large 2", "After 1"])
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
