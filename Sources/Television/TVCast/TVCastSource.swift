import Foundation

/// One station's fetching, decoding and clock, shared by every output tuned to it (Lastenheft
/// 67, 10.1): the station is fetched and decoded once, and all outputs play it at the same
/// position on the same clock, each with its own shader, set, MilkDrop and encoder. An output
/// that joins later gets the sound still waiting to be played, so a warm switch shows at once.
/// The last output to leave stops it.
final class TVCastSource {
    struct Listener {
        let frame: (TVCastDecoder.Frame) -> Void
        let sound: (TVCastDecoder.Sound) -> Void
        let error: (String) -> Void
    }

    let url: URL
    let isRadio: Bool
    private let queue = DispatchQueue(label: "RetroMac TV source")
    private var listeners: [Int: Listener] = [:]
    private var fetcher: TVCastFetcher?
    private var radio: TVCastRadio?
    private var decoder: TVCastDecoder?
    private var waiting: [TVCastDecoder.Sound] = []   // decoded, not yet due
    private var lastError: String?
    private let lock = NSLock()
    private var _offset: Double?

    /// Station seconds minus host seconds (CFAbsoluteTime), the same for every output; set once a
    /// second of the station waits, so its first picture is not followed by a stall.
    var offset: Double? { lock.lock(); defer { lock.unlock() }; return _offset }

    private static var all: [URL: TVCastSource] = [:]
    private static var nextToken = 0
    private static let registry = NSLock()

    /// The running source for `url` or a new one, and a token to leave it with.
    static func attach(_ url: URL, isRadio: Bool, _ l: Listener) -> (TVCastSource, Int) {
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
            s.waiting.forEach(l.sound)
            if let e = s.lastError { l.error(e) }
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
            fetcher = nil; radio = nil; decoder = nil; waiting.removeAll()
        }
    }

    /// Pictures up to a little ahead of `hostNow`, decoded only shortly before they are due.
    func decode(until hostNow: Double) {
        queue.async { [self] in
            guard let o = offset else { return }
            decoder?.decodeVideo(until: hostNow + o + 0.4)
            waiting.removeAll { $0.pts + Double($0.pcm.frameLength) / 48000 < hostNow + o - 0.5 }
        }
    }

    static var count: Int { registry.lock(); defer { registry.unlock() }; return all.count }

    private init(url: URL, isRadio: Bool) { self.url = url; self.isRadio = isRadio }

    private func start() {
        let sound: (TVCastDecoder.Sound) -> Void = { [weak self] s in
            self?.queue.async { guard let self else { return }; self.waiting.append(s); self.listeners.values.forEach { $0.sound(s) }; self.settle() }
        }
        let failed: (String) -> Void = { [weak self] e in self?.queue.async { self?.lastError = e; self?.listeners.values.forEach { $0.error(e) } } }
        if isRadio {
            let r = TVCastRadio(url: url)
            r.onSound = sound
            r.onError = failed
            radio = r
            r.start()
            return
        }
        let dec = TVCastDecoder()
        dec.onFrame = { [weak self] f in self?.queue.async { self?.listeners.values.forEach { $0.frame(f) } } }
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
    private func settle() {
        guard offset == nil else { return }
        let now = CFAbsoluteTimeGetCurrent()
        var o: Double?
        if isRadio, let first = waiting.map(\.pts).min(), let last = waiting.map(\.pts).max(), last - first >= 1 { o = first - now }
        if !isRadio, let dec = decoder, let first = dec.videoStart, let last = dec.videoEnd, last - first >= 1 { o = first - now - 0.3 }
        guard let o else { return }
        lock.lock(); _offset = o; lock.unlock()
    }
}
