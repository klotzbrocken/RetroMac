import CommonCrypto
import Foundation

/// Follows a station's live HLS playlists and hands over each new transport-stream segment once,
/// in order per track: the picture's variant nearest 720p and, where the station sends its sound
/// separately (Pluto), the default audio rendition as track 1. AES-128 segments are decrypted
/// with the key the playlist names, as any HLS player does; DRM (SAMPLE-AES, key formats other
/// than identity) and fMP4 segments are refused, those stay Mac only (Lastenheft 67, 5).
final class TVCastFetcher {
    struct Piece { let data: Data; let track: Int; let discontinuity: Int; let date: Date? }
    struct Segment: Equatable {
        let seq: Int; let url: URL; let key: URL?; let iv: Data?; let discontinuity: Int; let date: Date?
    }
    enum Refusal: Error, Equatable { case drm, fmp4 }

    var onSegment: ((Piece) -> Void)?
    var onError: ((String) -> Void)?
    private let url: URL
    private var stopped = false
    private var keys: [URL: Data] = [:]
    private let session: URLSession = {
        let q = OperationQueue(); q.maxConcurrentOperationCount = 1   // one queue for both tracks' state
        return URLSession(configuration: .ephemeral, delegate: nil, delegateQueue: q)
    }()

    init(url: URL) { self.url = url }
    func stop() { stopped = true; session.invalidateAndCancel() }

    func start() {
        get(url) { [self] text, base in
            guard text.contains("#EXT-X-STREAM-INF") else { return follow(url, track: 0, last: -1, back: 2) }
            guard let pick = Self.variant(text, base: base) else { onError?("no variant"); return }
            follow(pick.video, track: 0, last: -1, back: 2)
            if let audio = pick.audio { follow(audio, track: 1, last: -1, back: 3) }   // a little more sound, cut to the picture later
        }
    }

    private func get(_ u: URL, then: @escaping (String, URL) -> Void) {
        session.dataTask(with: Self.secure(u)) { [weak self] data, response, error in
            guard let self, !self.stopped else { return }
            guard let data, let text = String(data: data, encoding: .utf8), text.hasPrefix("#EXTM3U") else {
                self.onError?(error?.localizedDescription ?? "no playlist")
                return self.later(4) { self.get(u, then: then) }
            }
            then(text, response?.url ?? u)   // after redirects, as Pluto's jmp2.uk links use
        }.resume()
    }

    /// One media playlist: the newest `back` segments on the first look, then every new one.
    private func follow(_ media: URL, track: Int, last: Int, back: Int) {
        get(media) { [self] text, base in
            let list: (segments: [Segment], target: Double)
            do { list = try Self.segments(text, base: base) } catch {
                onError?(error as? Refusal == .drm ? "DRM: Mac only" : "fMP4 segments: Mac only in this proof"); return
            }
            let fresh = list.segments.filter { $0.seq > last }.suffix(last < 0 ? back : .max)
            load(Array(fresh), track: track) { done in
                self.later(max(1, list.target / 2)) { self.follow(media, track: track, last: done ?? last, back: back) }
            }
        }
    }

    private func load(_ list: [Segment], track: Int, done: Int? = nil, then: @escaping (Int?) -> Void) {
        guard let s = list.first, !stopped else { return then(done) }
        key(s.key) { [self] key in
            session.dataTask(with: Self.secure(s.url)) { [weak self] data, _, _ in
                guard let self, !self.stopped else { return }
                var next = done
                if let data, let plain = s.key == nil ? data : key.flatMap({ Self.decrypt(data, key: $0, iv: s.iv ?? Self.iv(s.seq)) }) {
                    next = s.seq
                    self.onSegment?(Piece(data: plain, track: track, discontinuity: s.discontinuity, date: s.date))
                }
                self.load(Array(list.dropFirst()), track: track, done: next, then: then)
            }.resume()
        }
    }

    private func key(_ u: URL?, then: @escaping (Data?) -> Void) {
        guard let u else { return then(nil) }
        if let k = keys[u] { return then(k) }
        session.dataTask(with: Self.secure(u)) { [weak self] data, _, _ in
            guard let self, !self.stopped else { return }
            if let data, data.count == 16 { self.keys[u] = data }
            then(self.keys[u])
        }.resume()
    }

    private func later(_ s: Double, _ work: @escaping () -> Void) {
        DispatchQueue.global().asyncAfter(deadline: .now() + s) { [weak self] in
            guard let self, !self.stopped else { return }
            self.session.delegateQueue.addOperation(work)
        }
    }

    // MARK: Playlists

    /// The picture's variant (height nearest 720, else the highest bandwidth up to 4 Mbit/s) and its default sound.
    /// App Transport Security refuses plain http here (only AVFoundation may load media without it),
    /// so http goes as https; a station that has no https could not have loaded anyway.
    static func secure(_ u: URL) -> URL {
        guard u.scheme?.lowercased() == "http", var c = URLComponents(url: u, resolvingAgainstBaseURL: true) else { return u }
        c.scheme = "https"
        if c.port == 80 { c.port = nil }
        return c.url ?? u
    }

    static func variant(_ text: String, base: URL) -> (video: URL, audio: URL?)? {
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        typealias Variant = (url: URL, height: Int, bandwidth: Int, audio: String?)
        let fits = { (bw: Int) in bw <= 4_000_000 }
        func better(_ c: Variant, _ b: Variant) -> Bool {
            if c.height > 0 || b.height > 0 { return abs(c.height - 720) < abs(b.height - 720) }
            if fits(c.bandwidth) != fits(b.bandwidth) { return fits(c.bandwidth) }
            return fits(c.bandwidth) ? c.bandwidth > b.bandwidth : c.bandwidth < b.bandwidth
        }
        var best: Variant?
        for (i, l) in lines.enumerated() where l.hasPrefix("#EXT-X-STREAM-INF") && i + 1 < lines.count {
            guard let u = URL(string: lines[i + 1], relativeTo: base)?.absoluteURL else { continue }
            let c: Variant = (u, attr(l, "RESOLUTION").flatMap { Int($0.split(separator: "x").last ?? "") } ?? 0,
                              attr(l, "BANDWIDTH").flatMap(Int.init) ?? 0, attr(l, "AUDIO"))
            if best == nil || better(c, best!) { best = c }
        }
        guard let best else { return nil }
        let renditions = lines.filter { $0.hasPrefix("#EXT-X-MEDIA:") && attr($0, "TYPE") == "AUDIO" && attr($0, "GROUP-ID") == best.audio }
        let audio = (renditions.first { attr($0, "DEFAULT") == "YES" } ?? renditions.first).flatMap { attr($0, "URI") }
        return (best.url, audio.flatMap { URL(string: $0, relativeTo: base)?.absoluteURL })
    }

    static func segments(_ text: String, base: URL) throws -> (segments: [Segment], target: Double) {
        var out: [Segment] = []
        var seq = 0, disc = 0, target = 6.0, duration = 0.0
        var key: URL?, iv: Data?, date: Date?
        for l in text.components(separatedBy: .newlines).map({ $0.trimmingCharacters(in: .whitespaces) }) where !l.isEmpty {
            if l.hasPrefix("#EXT-X-MEDIA-SEQUENCE:") { seq = Int(l.dropFirst(22)) ?? 0 }
            else if l.hasPrefix("#EXT-X-DISCONTINUITY-SEQUENCE:") { disc = Int(l.dropFirst(30)) ?? 0 }
            else if l == "#EXT-X-DISCONTINUITY" { disc += 1 }
            else if l.hasPrefix("#EXT-X-TARGETDURATION:") { target = Double(l.dropFirst(22)) ?? 6 }
            else if l.hasPrefix("#EXTINF:") { duration = Double(l.dropFirst(8).split(separator: ",").first ?? "") ?? 0 }
            else if l.hasPrefix("#EXT-X-PROGRAM-DATE-TIME:") { date = parseDate(String(l.dropFirst(25))) }
            else if l.hasPrefix("#EXT-X-MAP") { throw Refusal.fmp4 }
            else if l.hasPrefix("#EXT-X-KEY:") {
                let method = attr(l, "METHOD"), format = attr(l, "KEYFORMAT")
                if method == "NONE" { key = nil; iv = nil; continue }
                guard method == "AES-128", format == nil || format == "identity", let u = attr(l, "URI") else { throw Refusal.drm }
                key = URL(string: u, relativeTo: base)?.absoluteURL
                iv = attr(l, "IV").flatMap(hex)
            } else if !l.hasPrefix("#"), let u = URL(string: l, relativeTo: base)?.absoluteURL {
                out.append(Segment(seq: seq, url: u, key: key, iv: iv, discontinuity: disc, date: date))
                seq += 1
                date = date?.addingTimeInterval(duration)
            }
        }
        return (out, target)
    }

    /// An attribute of an HLS tag, quotes removed.
    static func attr(_ line: String, _ name: String) -> String? {
        guard let r = line.range(of: "[:,]\(name)=(\"[^\"]*\"|[^,]*)", options: .regularExpression) else { return nil }
        return String(line[r].dropFirst(name.count + 2)).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
    }

    private static func parseDate(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    private static func hex(_ s: String) -> Data? {
        let h = s.lowercased().hasPrefix("0x") ? String(s.dropFirst(2)) : s
        guard h.count == 32 else { return nil }
        return Data((0..<16).compactMap { UInt8(h.dropFirst($0 * 2).prefix(2), radix: 16) })
    }

    /// Without an IV attribute HLS takes the segment's sequence number, big-endian in 16 bytes.
    static func iv(_ seq: Int) -> Data { Data(repeating: 0, count: 8) + withUnsafeBytes(of: UInt64(seq).bigEndian) { Data($0) } }

    static func decrypt(_ data: Data, key: Data, iv: Data) -> Data? {
        var out = Data(count: data.count + kCCBlockSizeAES128)
        var moved = 0
        let status = out.withUnsafeMutableBytes { o in data.withUnsafeBytes { d in key.withUnsafeBytes { k in iv.withUnsafeBytes { v in
            CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding), k.baseAddress, key.count,
                    v.baseAddress, d.baseAddress, data.count, o.baseAddress, o.count, &moved)
        } } } }
        guard status == kCCSuccess else { return nil }
        return out.prefix(moved)
    }
}
