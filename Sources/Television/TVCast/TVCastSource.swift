import Foundation

/// One station's fetching, decoding and clock, shared by every output tuned to it (Lastenheft
/// 67, 10.1): the station is fetched and decoded once, and all outputs play it at the same
/// position on the same clock, each with its own shader, set, MilkDrop and encoder. Pictures and
/// sound go into one buffer that every output takes from once per frame (`take`), so an output
/// that joins later gets what is still waiting and a warm switch shows at once. The last output
/// to leave stops it.
final class TVCastSource {
    let url: URL
    let isRadio: Bool
    private let queue = DispatchQueue(label: "RetroMac TV source")
    private var listeners: [Int: (String) -> Void] = [:]   // error reports
    private var fetcher: TVCastFetcher?
    private var radio: TVCastRadio?
    private var decoder: TVCastDecoder?
    private var lastError: String?
    private let lock = NSLock()   // guards the buffer and the clock
    private var frames: [(n: Int, f: TVCastDecoder.Frame)] = []
    private var sounds: [(n: Int, s: TVCastDecoder.Sound)] = []
    private var count = 0
    private var _offset: Double?

    /// Station seconds minus host seconds (CFAbsoluteTime), the same for every output; set once a
    /// second of the station waits, so its first picture is not followed by a stall.
    var offset: Double? { lock.lock(); defer { lock.unlock() }; return _offset }

    private static var all: [URL: TVCastSource] = [:]
    private static var nextToken = 0
    private static let registry = NSLock()

    /// The running source for `url` or a new one, and a token to leave it with.
    static func attach(_ url: URL, isRadio: Bool, error l: @escaping (String) -> Void) -> (TVCastSource, Int) {
        registry.lock()
        let s = all[url] ?? TVCastSource(url: url, isRadio: isRadio)
        let isNew = all[url] == nil
        all[url] = s
        nextToken += 1
        let token = nextToken
        registry.unlock()
        s.queue.async {
            s.listeners[token] = l
            if isNew { s.start() }
            if let e = s.lastError { l(e) }
        }
        return (s, token)
    }

    func detach(_ token: Int) {
        queue.async { [self] in
            listeners[token] = nil
            guard listeners.isEmpty else { return }
            Self.registry.lock()
            if Self.all[url] === self { Self.all[url] = nil }
            Self.registry.unlock()
            fetcher?.stop(); radio?.stop()
            fetcher = nil; radio = nil; decoder = nil
            lock.lock(); frames.removeAll(); sounds.removeAll(); lock.unlock()
        }
    }

    /// Pictures up to a little ahead of `hostNow`, decoded only shortly before they are due.
    func decode(until hostNow: Double) {
        queue.async { [self] in
            guard let o = offset else { return }
            decoder?.decodeVideo(until: hostNow + o + 0.4)
            lock.lock()
            frames.removeAll { $0.f.pts < hostNow + o - 1 }
            sounds.removeAll { $0.s.pts + Double($0.s.pcm.frameLength) / 48000 < hostNow + o - 0.5 }
            lock.unlock()
        }
    }

    /// Everything added since `cursor`, which moves on.
    func take(after cursor: inout Int) -> ([TVCastDecoder.Frame], [TVCastDecoder.Sound]) {
        lock.lock(); defer { lock.unlock() }
        let c = cursor
        cursor = count
        return (frames.filter { $0.n > c }.map(\.f), sounds.filter { $0.n > c }.map(\.s))
    }

    static var count: Int { registry.lock(); defer { registry.unlock() }; return all.count }

    private init(url: URL, isRadio: Bool) { self.url = url; self.isRadio = isRadio }

    private func start() {
        let sound: (TVCastDecoder.Sound) -> Void = { [weak self] s in
            guard let self else { return }
            lock.lock(); count += 1; sounds.append((count, s)); lock.unlock()
            if isRadio { settle() }
        }
        let failed: (String) -> Void = { [weak self] e in self?.queue.async { self?.lastError = e; self?.listeners.values.forEach { $0(e) } } }
        if isRadio {
            let r = TVCastRadio(url: url)
            r.onSound = sound
            r.onError = failed
            radio = r
            r.start()
            return
        }
        let dec = TVCastDecoder()
        dec.onFrame = { [weak self] f in guard let self else { return }; lock.lock(); count += 1; frames.append((count, f)); lock.unlock() }
        dec.onSound = sound
        decoder = dec
        let f = TVCastFetcher(url: url)
        f.onSegment = { [weak self] p in
            self?.queue.async { dec.feed(segment: p.data, track: p.track, discontinuity: p.discontinuity, date: p.date); self?.settle() }
        }
        f.onError = failed
        fetcher = f
        f.start()
    }

    /// Fixes the clock once a second of the station waits; the decoder gets 0.3 s head start.
    /// Radio calls it from the stream's thread, video from this queue after each segment.
    private func settle() {
        guard offset == nil else { return }
        let now = CFAbsoluteTimeGetCurrent()
        var o: Double?
        lock.lock(); let pts = sounds.map(\.s.pts); lock.unlock()
        if isRadio, let first = pts.min(), let last = pts.max(), last - first >= 1 { o = first - now }
        if !isRadio, let dec = decoder, let first = dec.videoStart, let last = dec.videoEnd, last - first >= 1 { o = first - now - 0.3 }
        guard let o else { return }
        lock.lock(); _offset = o; lock.unlock()
    }
}
