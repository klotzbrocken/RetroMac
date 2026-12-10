import AppKit
import Network
import dnssd
import PDFKit
import CoreGraphics

/// RetroMac's nine-pin printer as a real printer: a small IPP Everywhere printer on this Mac's
/// loopback, announced by Bonjour to this Mac only, so it stands in every app's Print dialog
/// beside the real printers and macOS drives it with its own AirPrint driver; nothing is
/// installed. The job arrives as a PDF (or Apple raster, decoded to one) and goes to `onJob`; it
/// stays "printing" in the Mac's print queue until the window reports it done (`setState`), and a
/// cancel there reaches the window through `onCancel`.
final class DotMatrixPrinter {
    static let shared = DotMatrixPrinter()
    static let name = "RetroMac Dot Matrix"

    /// Called on the main queue with each job's pages, name and id.
    var onJob: ((PDFDocument, String, Int) -> Void)?
    /// Called on the main queue when the Mac's print queue cancels a job still printing or waiting.
    var onCancel: ((Int) -> Void)?
    private(set) var port: UInt16 = 0
    var isRunning: Bool { listener != nil }

    private var listener: NWListener?
    private var service: DNSServiceRef?
    fileprivate let queue = DispatchQueue(label: "retromac.dotmatrix.ipp")
    private let started = Date()
    private var nextJobID = 1
    private var jobs: [Int: Job] = [:]

    /// IPP job states: 3 pending (data still coming), 5 processing (waiting in the window or
    /// printing), 7 canceled, 8 aborted (unreadable), 9 completed (the last page came out).
    private struct Job { var name: String; var format: String; var data = Data(); var state: Int32 = 3 }
    private static let keptJobs = 50

    /// The window's word on a job: printed (9) or stopped (7). A job already ended stays as it is.
    func setState(_ id: Int, _ state: Int32) {
        queue.async {
            guard self.jobs[id]?.state == 5 else { return }
            self.jobs[id]?.state = state
        }
    }

    /// One id per Mac, so macOS keeps knowing it as the same printer.
    private lazy var uuid: String = {
        let key = "dotMatrixPrinterUUID"
        if let u = UserDefaults.standard.string(forKey: key) { return u }
        let u = UUID().uuidString.lowercased(); UserDefaults.standard.set(u, forKey: key); return u
    }()

    /// Listens on the loopback only and, with `announce`, tells this Mac's Print dialogs.
    /// The port is kept from run to run: macOS writes it into the queue it makes for the printer.
    func start(announce: Bool = true, ready: ((UInt16) -> Void)? = nil) {
        guard listener == nil else { return }
        let key = "dotMatrixPrinterPort"
        let saved = UInt16(clamping: announce ? UserDefaults.standard.integer(forKey: key) : 0)
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: saved) ?? .any)   // never on the network
        guard let l = try? NWListener(using: params) else { return }
        l.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                guard let p = l.port?.rawValue else { return }
                self.port = p
                if announce { UserDefaults.standard.set(Int(p), forKey: key); self.announce(port: p) }
                DispatchQueue.main.async { ready?(p) }
            case .failed:
                self.stop()   // or it would still count as running, and never start again
                guard saved != 0 else { return }
                // The kept port is taken (RetroMac and RetroMac Dev at once): any other one.
                UserDefaults.standard.removeObject(forKey: key)
                self.start(announce: announce, ready: ready)
            default: break
            }
        }
        l.newConnectionHandler = { [weak self] c in
            guard let self else { c.cancel(); return }
            IPPConnection(c, printer: self).start()
        }
        listener = l
        l.start(queue: queue)
    }

    func stop() {
        if let s = service { DNSServiceRefDeallocate(s); service = nil }
        listener?.cancel(); listener = nil; port = 0
    }

    // MARK: Bonjour

    private func announce(port: UInt16) {
        let txt = Self.txt([
            ("txtvers", "1"), ("qtotal", "1"), ("rp", "ipp/print"), ("ty", Self.name),
            ("product", "(\(Self.name))"), ("note", "This Mac"), ("adminurl", "http://localhost:\(port)/"),
            ("pdl", "application/pdf,image/urf"), ("URF", Self.urf.joined(separator: ",")),
            ("Color", "F"), ("Duplex", "F"), ("kind", "document"), ("PaperMax", "legal-A4"),
            ("priority", "50"), ("UUID", uuid),
        ])
        var ref: DNSServiceRef?
        // LocalOnly (interface index -1): seen by this Mac's browsers, never on the network.
        let err = txt.withUnsafeBytes {
            DNSServiceRegister(&ref, 0, UInt32.max, Self.name, "_ipp._tcp,_print,_universal", nil, nil,
                               port.bigEndian, UInt16($0.count), $0.baseAddress, nil, nil)
        }
        if err == kDNSServiceErr_NoError { service = ref }
    }

    static func txt(_ pairs: [(String, String)]) -> Data {
        var d = Data()
        for (k, v) in pairs {
            let e = Data("\(k)=\(v)".utf8).prefix(255)
            d.append(UInt8(e.count)); d.append(e)
        }
        return d
    }

    /// A4, Letter, Legal and A5 in hundredths of a millimetre, as IPP counts.
    static let sizes: [(Int32, Int32)] = [(21000, 29700), (21590, 27940), (21590, 35560), (14800, 21000)]
    static let margin: Int32 = 423

    static func mediaCol(_ size: (Int32, Int32)) -> [(String, UInt8, Data)] {
        [("media-size", IPP.collectionTag, IPP.collection([("x-dimension", IPP.integer, IPP.int32(size.0)), ("y-dimension", IPP.integer, IPP.int32(size.1))])),
         ("media-bottom-margin", IPP.integer, IPP.int32(margin)), ("media-left-margin", IPP.integer, IPP.int32(margin)),
         ("media-right-margin", IPP.integer, IPP.int32(margin)), ("media-top-margin", IPP.integer, IPP.int32(margin)),
         ("media-source", IPP.keyword, IPP.text("tractor")), ("media-type", IPP.keyword, IPP.text("stationery"))]
    }

    static let urf = ["V1.4", "CP1", "PQ4", "RS300", "W8", "DM1"]

    // MARK: IPP

    /// Answers one IPP request; `body` is the request with its document data.
    fileprivate func handle(_ body: Data) -> Data {
        guard let req = IPP.Message.decode(body) else { return IPP.Message(code: 0x0400, id: 0).encode() }   // client-error-bad-request
        var res = IPP.Message(code: 0x0000, id: req.id)
        res.major = req.major; res.minor = req.minor   // answered in the version asked
        res.groups = [(IPP.operationGroup, [
            .init(IPP.charset, "attributes-charset", [IPP.text("utf-8")]),
            .init(IPP.naturalLanguage, "attributes-natural-language", [IPP.text("en")]),
        ])]
        let op = req.operation
        switch req.code {
        case 0x000B:   // Get-Printer-Attributes
            res.groups.append((IPP.printerGroup, printerAttributes()))
        case 0x0004, 0x003C:   // Validate-Job, Identify-Printer
            break
        case 0x0002, 0x0005:   // Print-Job, Create-Job
            let id = nextJobID; nextJobID += 1
            var job = Job(name: op["job-name"].flatMap(IPP.string) ?? "Untitled",
                          format: op["document-format"].flatMap(IPP.string) ?? "application/octet-stream")
            if req.code == 0x0002 { job.data = req.data; finish(&job, id) }
            if job.state == 8 { res.code = 0x040A }   // client-error-document-format-not-supported
            jobs[id] = job; trimJobs()
            res.groups.append((IPP.jobGroup, jobAttributes(id, job)))
        case 0x0006:   // Send-Document
            guard let id = jobID(op), var job = jobs[id] else { res.code = 0x0406; break }   // not-found
            guard job.state == 3 else { res.code = 0x040C; break }                             // not-possible
            guard req.data.count <= HTTPReader.maxBody - job.data.count else {   // all its documents together
                job.state = 8; job.data = Data(); jobs[id] = job
                res.code = 0x0408; break   // client-error-request-entity-too-large
            }
            job.data.append(req.data)
            if let f = op["document-format"].flatMap(IPP.string) { job.format = f }
            if op["last-document"].flatMap(IPP.bool) ?? true { finish(&job, id) }
            if job.state == 8 { res.code = 0x040A }
            jobs[id] = job
            res.groups.append((IPP.jobGroup, jobAttributes(id, job)))
        case 0x0008:   // Cancel-Job: one still coming in, waiting or printing
            guard let id = jobID(op), var job = jobs[id] else { res.code = 0x0406; break }
            guard job.state == 3 || job.state == 5 else { res.code = 0x040C; break }
            let wasPrinting = job.state == 5
            job.state = 7; job.data = Data(); jobs[id] = job
            if wasPrinting { DispatchQueue.main.async { self.onCancel?(id) } }
        case 0x0009:   // Get-Job-Attributes
            guard let id = jobID(op), let job = jobs[id] else { res.code = 0x0406; break }
            res.groups.append((IPP.jobGroup, jobAttributes(id, job)))
        case 0x000A:   // Get-Jobs: the open ones unless the completed are asked for
            let completed = op["which-jobs"].flatMap(IPP.string) == "completed"
            for (id, job) in jobs.sorted(by: { $0.key < $1.key }) where [3, 5].contains(job.state) != completed {
                res.groups.append((IPP.jobGroup, jobAttributes(id, job)))
            }
        default:
            res.code = 0x0501   // server-error-operation-not-supported
        }
        return res.encode()
    }

    private func jobID(_ op: [String: Data]) -> Int? {
        op["job-id"].flatMap(IPP.int) ?? op["job-uri"].flatMap(IPP.string).flatMap { Int($0.split(separator: "/").last ?? "") }
    }

    /// The pages handed to the window, the data let go; unreadable data ends the job as aborted.
    private func finish(_ job: inout Job, _ id: Int) {
        let data = job.data
        job.data = Data()
        guard let doc = Self.document(data), doc.pageCount > 0 else { job.state = 8; return }
        job.state = 5
        let name = job.name
        DispatchQueue.main.async { self.onJob?(doc, name, id) }
    }

    /// Open jobs and the last few ended ones; the rest are forgotten.
    private func trimJobs() {
        let ended = jobs.filter { ![3, 5].contains($0.value.state) }.keys.sorted()
        for id in ended.dropLast(Self.keptJobs) { jobs[id] = nil }
    }

    /// The pages of a job: a PDF as it is, Apple raster (URF) drawn into one.
    static func document(_ data: Data) -> PDFDocument? {
        if data.starts(with: Data("UNIRAST".utf8)) { return URF.document(data) }
        return PDFDocument(data: data)
    }

    private func jobAttributes(_ id: Int, _ job: Job) -> [IPP.Attribute] {
        [.init(IPP.uri, "job-uri", [IPP.text("ipp://localhost:\(port)/ipp/print/\(id)")]),
         .init(IPP.integer, "job-id", [IPP.int32(Int32(id))]),
         .init(IPP.enumTag, "job-state", [IPP.int32(job.state)]),
         .init(IPP.keyword, "job-state-reasons", [IPP.text(Self.reason(job.state))]),
         .init(IPP.name, "job-name", [IPP.text(job.name)])]
    }

    static func reason(_ state: Int32) -> String {
        switch state {
        case 5: return "job-printing"
        case 7: return "job-canceled-by-user"
        case 8: return "document-format-error"
        case 9: return "job-completed-successfully"
        default: return "none"
        }
    }

    private func printerAttributes() -> [IPP.Attribute] {
        let open = jobs.values.filter { [3, 5].contains($0.state) }.count
        let k = IPP.keyword, t = IPP.text
        let a4 = Locale.current.region?.identifier != "US" && Locale.current.region?.identifier != "CA"
        let base = "ipp://localhost:\(port)/ipp/print"
        return [
            .init(IPP.uri, "printer-uri-supported", [t(base)]),
            .init(k, "uri-authentication-supported", [t("none")]),
            .init(k, "uri-security-supported", [t("none")]),
            .init(IPP.name, "printer-name", [t(Self.name)]),
            .init(IPP.textTag, "printer-info", [t(Self.name)]),
            .init(IPP.textTag, "printer-location", [t("This Mac")]),
            .init(IPP.textTag, "printer-make-and-model", [t(Self.name)]),
            .init(IPP.uri, "printer-more-info", [t("http://localhost:\(port)/")]),
            .init(IPP.textTag, "printer-device-id", [t("MFG:RetroMac;MDL:Dot Matrix;CMD:PDF,URF;CLS:PRINTER;")]),
            .init(IPP.uri, "printer-uuid", [t("urn:uuid:" + uuid)]),
            .init(IPP.enumTag, "printer-state", [IPP.int32(open > 0 ? 4 : 3)]),   // processing or idle
            .init(k, "printer-state-reasons", [t("none")]),
            .init(IPP.boolean, "printer-is-accepting-jobs", [IPP.bool(true)]),
            .init(IPP.integer, "printer-up-time", [IPP.int32(Int32(max(1, Date().timeIntervalSince(started))))]),
            .init(IPP.integer, "queued-job-count", [IPP.int32(Int32(open))]),
            .init(k, "printer-kind", [t("document")]),
            .init(IPP.enumTag, "operations-supported", [0x02, 0x04, 0x05, 0x06, 0x08, 0x09, 0x0A, 0x0B, 0x3C].map { IPP.int32($0) }),
            .init(IPP.charset, "charset-configured", [t("utf-8")]),
            .init(IPP.charset, "charset-supported", [t("utf-8")]),
            .init(IPP.naturalLanguage, "natural-language-configured", [t("en")]),
            .init(IPP.naturalLanguage, "generated-natural-language-supported", [t("en")]),
            .init(IPP.mime, "document-format-default", [t("application/pdf")]),
            .init(IPP.mime, "document-format-supported", [t("application/pdf"), t("image/urf")]),
            .init(k, "compression-supported", [t("none")]),
            .init(k, "pdl-override-supported", [t("attempted")]),
            .init(k, "ipp-versions-supported", [t("1.1"), t("2.0")]),
            .init(k, "ipp-features-supported", [t("none")]),
            .init(IPP.boolean, "color-supported", [IPP.bool(false)]),
            .init(IPP.integer, "copies-default", [IPP.int32(1)]),
            .init(IPP.range, "copies-supported", [IPP.int32(1) + IPP.int32(1)]),
            .init(IPP.enumTag, "finishings-default", [IPP.int32(3)]),
            .init(IPP.enumTag, "finishings-supported", [IPP.int32(3)]),
            .init(k, "media-default", [t(a4 ? "iso_a4_210x297mm" : "na_letter_8.5x11in")]),
            .init(k, "media-ready", [t(a4 ? "iso_a4_210x297mm" : "na_letter_8.5x11in")]),
            .init(k, "media-supported", ["iso_a4_210x297mm", "na_letter_8.5x11in", "na_legal_8.5x14in", "iso_a5_148x210mm"].map(t)),
            .init(k, "media-type-supported", [t("stationery")]),
            IPP.Attribute(collections: "media-col-default", [Self.mediaCol(a4 ? Self.sizes[0] : Self.sizes[1])]),
            IPP.Attribute(collections: "media-col-ready", [Self.mediaCol(a4 ? Self.sizes[0] : Self.sizes[1])]),
            IPP.Attribute(collections: "media-col-database", Self.sizes.map(Self.mediaCol)),
            .init(k, "media-source-supported", [t("tractor")]),
            .init(IPP.integer, "media-bottom-margin-supported", [IPP.int32(423)]),
            .init(IPP.integer, "media-top-margin-supported", [IPP.int32(423)]),
            .init(IPP.integer, "media-left-margin-supported", [IPP.int32(423)]),
            .init(IPP.integer, "media-right-margin-supported", [IPP.int32(423)]),
            .init(k, "multiple-document-handling-supported", [t("separate-documents-uncollated-copies"), t("separate-documents-collated-copies")]),
            .init(IPP.enumTag, "orientation-requested-default", [IPP.int32(3)]),
            .init(IPP.enumTag, "orientation-requested-supported", [IPP.int32(3), IPP.int32(4)]),
            .init(k, "output-bin-default", [t("face-up")]),
            .init(k, "output-bin-supported", [t("face-up")]),
            .init(IPP.integer, "pages-per-minute", [IPP.int32(1)]),
            .init(k, "print-color-mode-default", [t("monochrome")]),
            .init(k, "print-color-mode-supported", [t("monochrome")]),
            .init(IPP.enumTag, "print-quality-default", [IPP.int32(4)]),
            .init(IPP.enumTag, "print-quality-supported", [IPP.int32(4)]),
            .init(IPP.resolution, "printer-resolution-default", [IPP.dpi(300)]),
            .init(IPP.resolution, "printer-resolution-supported", [IPP.dpi(300)]),
            .init(k, "sides-default", [t("one-sided")]),
            .init(k, "sides-supported", [t("one-sided")]),
            .init(k, "urf-supported", Self.urf.map(t)),
        ]
    }
}

// MARK: - HTTP on one connection

/// One client: HTTP/1.1 requests one after the other, `Expect: 100-continue` and chunked bodies
/// as CUPS sends them; POSTs are IPP, a GET gets a line saying what this is.
private final class IPPConnection {
    private let c: NWConnection
    private let printer: DotMatrixPrinter
    private var http = HTTPReader()
    private var continued = false

    init(_ c: NWConnection, printer: DotMatrixPrinter) { self.c = c; self.printer = printer }

    func start() { c.start(queue: printer.queue); receive() }

    private func receive() {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { data, _, done, error in
            if let data { self.http.append(data); guard self.process() else { return } }
            if done || error != nil { self.c.cancel(); return }
            self.receive()
        }
    }

    /// Answers what came in so far; false once the request is refused and the connection ends.
    private func process() -> Bool {
        while true {
            switch http.next() {
            case .more(let wantsContinue):
                if wantsContinue && !continued { continued = true; send(Data("HTTP/1.1 100 Continue\r\n\r\n".utf8)) }
                return true
            case .refused(let code):
                c.send(content: HTTPReader.response(code, type: "text/plain", body: Data()), contentContext: .finalMessage,
                       completion: .contentProcessed { [c] _ in c.cancel() })
                return false
            case .request(let method, let body):
                continued = false
                if method == "POST" { send(HTTPReader.response(200, type: "application/ipp", body: printer.handle(body))) }
                else { send(HTTPReader.response(200, type: "text/plain", body: Data("\(DotMatrixPrinter.name): RetroMac's nine-pin printer.\n".utf8))) }
            }
        }
    }

    private func send(_ d: Data) { c.send(content: d, completion: .contentProcessed { _ in }) }
}

/// Reads HTTP requests as their bytes arrive, each byte once. A length counts only after it was
/// read as a number and checked against the limits, and nothing is reserved for what is only
/// announced: a request that is malformed or too large is refused, which ends its connection.
struct HTTPReader {
    /// The limits: 64 KB of header (and of trailer lines), 1 KB for a chunk's size line, and 256 MB
    /// of data in one request, all its chunks together, and in one print job.
    static let maxHeader = 64 << 10, maxSizeLine = 1 << 10, maxBody = 256 << 20

    enum Event: Equatable { case more(wantsContinue: Bool), refused(Int), request(method: String, body: Data) }
    private enum State { case head, fixed(Int), chunkSize, chunk(Int), chunkEnd, trailer(Int), refused(Int) }

    private let maxBody: Int
    private var state = State.head
    private var bytes: [UInt8] = [], at = 0   // `at`: read up to here
    private var method = "", wants = false, body = Data()

    init(maxBody: Int = HTTPReader.maxBody) { self.maxBody = maxBody }

    mutating func append(_ data: Data) {
        if case .refused = state { return }
        bytes.removeFirst(at); at = 0
        bytes.append(contentsOf: data)
    }

    mutating func next() -> Event {
        while true {
            switch state {
            case .head:
                guard let end = find([13, 10, 13, 10], within: Self.maxHeader) else {
                    if bytes.count - at > Self.maxHeader { state = .refused(400); continue }
                    return .more(wantsContinue: false)
                }
                let head = String(decoding: bytes[at..<end], as: UTF8.self)
                at = end + 4
                state = begin(head)
            case .fixed(let left), .chunk(let left):
                let n = min(left, bytes.count - at)
                body.append(contentsOf: bytes[at..<(at + n)]); at += n
                if case .chunk = state { state = n == left ? .chunkEnd : .chunk(left - n) }
                else if n == left { return finish() }
                else { state = .fixed(left - n) }
                if n < left { return .more(wantsContinue: wants && body.isEmpty) }
            case .chunkSize:
                guard let end = find([13, 10], within: Self.maxSizeLine) else {
                    if bytes.count - at > Self.maxSizeLine { state = .refused(400); continue }
                    return .more(wantsContinue: wants && body.isEmpty)
                }
                let text = String(decoding: bytes[at..<end], as: UTF8.self).prefix { $0 != ";" }
                at = end + 2
                guard let size = Self.length(text.trimmingCharacters(in: .whitespaces), radix: 16) else { state = .refused(400); continue }
                state = size > maxBody - body.count ? .refused(413) : size == 0 ? .trailer(Self.maxHeader) : .chunk(size)
            case .chunkEnd:
                guard bytes.count - at >= 2 else { return .more(wantsContinue: false) }
                state = bytes[at] == 13 && bytes[at + 1] == 10 ? .chunkSize : .refused(400)
                at += 2
            case .trailer(let left):   // lines up to an empty one
                guard let end = find([13, 10], within: left) else {
                    if bytes.count - at > left { state = .refused(400); continue }
                    return .more(wantsContinue: false)
                }
                let length = end - at
                at = end + 2
                if length == 0 { return finish() }
                state = .trailer(max(0, left - length - 2))
            case .refused(let code):
                bytes = []; at = 0; body = Data()
                return .refused(code)
            }
        }
    }

    /// What the header says comes next. A length that is missing means no data; one that is no
    /// number, is given twice with two values or stands beside chunks is refused.
    private mutating func begin(_ head: String) -> State {
        let lines = head.components(separatedBy: "\r\n")
        method = lines[0].split(separator: " ").first.map(String.init) ?? ""
        var headers: [String: [String]] = [:]
        for line in lines.dropFirst() {
            guard let i = line.firstIndex(of: ":"), i > line.startIndex, !line[..<i].contains(where: \.isWhitespace) else { return .refused(400) }
            headers[line[..<i].lowercased(), default: []] += line[line.index(after: i)...].split(separator: ",", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
        }
        wants = headers["expect"]?.first?.lowercased() == "100-continue"
        if let coding = headers["transfer-encoding"] {
            return coding.map { $0.lowercased() } == ["chunked"] && headers["content-length"] == nil ? .chunkSize : .refused(400)
        }
        let lengths = Set((headers["content-length"] ?? ["0"]).map { Self.length($0, radix: 10) })
        guard lengths.count == 1, let length = lengths.first ?? nil else { return .refused(400) }
        return length > maxBody ? .refused(413) : .fixed(length)
    }

    /// Plain digits only, no sign; a number too large for Int is simply larger than every limit.
    private static func length(_ text: String, radix: Int) -> Int? {
        guard !text.isEmpty, text.utf8.allSatisfy({ (48...57).contains($0) || radix == 16 && (65...70).contains($0 & 0xDF) }) else { return nil }
        return Int(text, radix: radix) ?? .max
    }

    private mutating func finish() -> Event {
        defer { body = Data(); state = .head }
        return .request(method: method, body: body)
    }

    private func find(_ needle: [UInt8], within limit: Int) -> Int? {
        var i = at
        while i + needle.count <= bytes.count, i - at <= limit {
            if bytes[i] == needle[0], bytes[i..<(i + needle.count)].elementsEqual(needle) { return i }
            i += 1
        }
        return nil
    }

    static func response(_ code: Int, type: String, body: Data) -> Data {
        let reason = code == 200 ? "OK" : code == 413 ? "Content Too Large" : "Bad Request"
        var d = Data("HTTP/1.1 \(code) \(reason)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\n\(code == 200 ? "" : "Connection: close\r\n")\r\n".utf8)
        d.append(body)
        return d
    }
}

// MARK: - IPP messages

enum IPP {
    static let operationGroup: UInt8 = 0x01, jobGroup: UInt8 = 0x02, endTag: UInt8 = 0x03, printerGroup: UInt8 = 0x04
    static let integer: UInt8 = 0x21, boolean: UInt8 = 0x22, enumTag: UInt8 = 0x23, resolution: UInt8 = 0x32, range: UInt8 = 0x33
    static let textTag: UInt8 = 0x41, name: UInt8 = 0x42, keyword: UInt8 = 0x44, uri: UInt8 = 0x45
    static let charset: UInt8 = 0x47, naturalLanguage: UInt8 = 0x48, mime: UInt8 = 0x49
    static let collectionTag: UInt8 = 0x34, endCollection: UInt8 = 0x37, memberName: UInt8 = 0x4A

    /// A collection's members after its begCollection: each a member name, then its value; a
    /// member that is itself a collection carries its members and end already in `value`.
    static func collection(_ members: [(String, UInt8, Data)]) -> Data {
        var d = Data()
        func tlv(_ tag: UInt8, _ v: Data) { d.append(tag); d.append(contentsOf: [0, 0]); d.append(UInt8(v.count >> 8)); d.append(UInt8(v.count & 0xFF)); d.append(v) }
        for (name, tag, value) in members {
            tlv(memberName, text(name))
            if tag == collectionTag { tlv(collectionTag, Data()); d.append(value) } else { tlv(tag, value) }
        }
        tlv(endCollection, Data())
        return d
    }

    struct Attribute: Equatable {
        var tag: UInt8, name: String, values: [Data]
        init(_ tag: UInt8, _ name: String, _ values: [Data]) { self.tag = tag; self.name = name; self.values = values }
        /// An attribute of collections: each value's members follow its begCollection.
        init(collections name: String, _ values: [[(String, UInt8, Data)]]) {
            self.init(IPP.collectionTag, name, values.map(IPP.collection))
        }
    }

    struct Message {
        var major: UInt8 = 2, minor: UInt8 = 0
        var code: UInt16   // operation in a request, status in a response
        var id: UInt32
        var groups: [(UInt8, [Attribute])] = []
        var data = Data()

        init(code: UInt16, id: UInt32) { self.code = code; self.id = id }

        /// The operation group's attributes by name.
        var operation: [String: Data] {
            var d: [String: Data] = [:]
            for (tag, attrs) in groups where tag == IPP.operationGroup { for a in attrs { d[a.name] = a.values.first } }
            return d
        }

        static func decode(_ data: Data) -> Message? {
            let b = [UInt8](data)
            guard b.count >= 9 else { return nil }
            var m = Message(code: UInt16(b[2]) << 8 | UInt16(b[3]), id: UInt32(b[4]) << 24 | UInt32(b[5]) << 16 | UInt32(b[6]) << 8 | UInt32(b[7]))
            m.major = b[0]; m.minor = b[1]
            var i = 8
            func u16() -> Int? { guard i + 2 <= b.count else { return nil }; defer { i += 2 }; return Int(b[i]) << 8 | Int(b[i + 1]) }
            while i < b.count {
                let tag = b[i]; i += 1
                if tag == IPP.endTag { m.data = Data(b[i...]); return m }
                if tag < 0x10 { m.groups.append((tag, [])); continue }
                guard !m.groups.isEmpty, let nl = u16(), i + nl <= b.count else { return nil }
                let name = String(decoding: b[i..<(i + nl)], as: UTF8.self); i += nl
                guard let vl = u16(), i + vl <= b.count else { return nil }
                let value = Data(b[i..<(i + vl)]); i += vl
                // A nameless value is one more value of the attribute before (collection members too).
                if nl == 0, !m.groups[m.groups.count - 1].1.isEmpty { m.groups[m.groups.count - 1].1[m.groups[m.groups.count - 1].1.count - 1].values.append(value) }
                else { m.groups[m.groups.count - 1].1.append(Attribute(tag, name, [value])) }
            }
            return nil   // no end tag
        }

        func encode() -> Data {
            var d = Data([major, minor, UInt8(code >> 8), UInt8(code & 0xFF)])
            d.append(IPP.int32(Int32(bitPattern: id)))
            func u16(_ n: Int) { d.append(UInt8(n >> 8)); d.append(UInt8(n & 0xFF)) }
            for (tag, attrs) in groups {
                d.append(tag)
                for a in attrs {
                    for (n, v) in a.values.enumerated() {
                        let name = n == 0 ? Data(a.name.utf8) : Data()
                        if a.tag == IPP.collectionTag { d.append(a.tag); u16(name.count); d.append(name); u16(0); d.append(v); continue }
                        d.append(a.tag); u16(name.count); d.append(name); u16(v.count); d.append(v)
                    }
                }
            }
            d.append(IPP.endTag)
            d.append(data)
            return d
        }
    }

    static func text(_ s: String) -> Data { Data(s.utf8) }
    static func int32(_ n: Int32) -> Data { withUnsafeBytes(of: n.bigEndian) { Data($0) } }
    static func bool(_ b: Bool) -> Data { Data([b ? 1 : 0]) }
    static func dpi(_ n: Int32) -> Data { int32(n) + int32(n) + Data([3]) }   // units 3: dots per inch
    static func string(_ d: Data) -> String? { String(data: d, encoding: .utf8) }
    static func int(_ d: Data) -> Int? { d.count == 4 ? Int(Int32(bigEndian: d.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) })) : nil }
    static func bool(_ d: Data) -> Bool? { d.count == 1 ? d.first != 0 : nil }
}

// MARK: - Apple raster

/// URF ("UNIRAST"), the raster AirPrint sends when it does not send a PDF: a page header, then
/// rows with a repeat count, each row's pixels run-length packed.
enum URF {
    static func document(_ data: Data) -> PDFDocument? {
        let b = [UInt8](data)
        guard b.count >= 12 else { return nil }
        func u32(_ i: Int) -> Int { Int(b[i]) << 24 | Int(b[i + 1]) << 16 | Int(b[i + 2]) << 8 | Int(b[i + 3]) }
        let doc = PDFDocument()
        var at = 12
        while at + 32 <= b.count {
            let bpp = Int(b[at]), w = u32(at + 12), h = u32(at + 16), dpi = max(1, u32(at + 20))
            at += 32
            let px = bpp / 8
            guard px == 1 || px == 3 || px == 4, (1...100_000).contains(w), (1...100_000).contains(h), w * h <= 200_000_000 else { return nil }
            var out = [UInt8](repeating: 255, count: w * h * px)
            var y = 0
            while y < h {
                guard at < b.count else { return nil }
                let repeats = Int(b[at]) + 1; at += 1
                var row = [UInt8](repeating: 255, count: w * px), x = 0
                while x < w {
                    guard at < b.count else { return nil }
                    let n = Int(b[at]); at += 1
                    if n == 0x80 { break }   // the rest of the row is white
                    if n < 0x80 {
                        guard at + px <= b.count else { return nil }
                        for _ in 0...n where x < w { row.replaceSubrange((x * px)..<((x + 1) * px), with: b[at..<(at + px)]); x += 1 }
                        at += px
                    } else {
                        let count = 257 - n
                        guard at + count * px <= b.count else { return nil }
                        for k in 0..<count where x < w { row.replaceSubrange((x * px)..<((x + 1) * px), with: b[(at + k * px)..<(at + (k + 1) * px)]); x += 1 }
                        at += count * px
                    }
                }
                for _ in 0..<repeats where y < h { out.replaceSubrange((y * w * px)..<((y + 1) * w * px), with: row); y += 1 }
            }
            let space = px == 1 ? CGColorSpaceCreateDeviceGray() : CGColorSpaceCreateDeviceRGB()
            let info: CGBitmapInfo = px == 4 ? CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue) : []
            guard let provider = CGDataProvider(data: Data(out) as CFData),
                  let img = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: bpp, bytesPerRow: w * px,
                                    space: space, bitmapInfo: info, provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
            else { return nil }
            let size = NSSize(width: CGFloat(w) * 72 / CGFloat(dpi), height: CGFloat(h) * 72 / CGFloat(dpi))
            guard let page = PDFPage(image: NSImage(cgImage: img, size: size)) else { return nil }
            doc.insert(page, at: doc.pageCount)
        }
        return doc.pageCount > 0 ? doc : nil
    }
}
