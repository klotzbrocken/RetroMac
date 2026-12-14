import AVFoundation
import Metal
import UniformTypeIdentifiers

/// One RetroMac TV output for the feasibility proof (Lastenheft 67, 8): a station fetched and
/// decoded on the Mac, played out on its own clock through a RetroMac shader into H.264 and AAC,
/// cut into fragmented-MP4 HLS segments in memory. Switching stations keeps the output's
/// timeline: the last picture holds and sound is silent until the new station's first picture.
///
/// shortcut: one output, a fixed 1280 × 720 at 25 fps, the renderer's synchronous wait per
/// frame on this queue and MPEG-TS stations with muxed H.264 and AAC-LC only; the product
/// needs the asynchronous export path of section 10.2 and per-receiver outputs.
final class TVCastEngine: NSObject, AVAssetWriterDelegate {
    struct Channel { let name: String; let url: URL }
    struct Segment { let seq: Int; let data: Data; let duration: Double; let wall: Date }
    struct Switch { let id: Int; let name: String; let requested: Date; var firstPicture: Date? }

    static let width = 1280, height = 720, fps = 25.0, sampleRate = 48000.0

    let channels: [Channel]
    private(set) var index: Int
    private let queue = DispatchQueue(label: "RetroMac TV output", qos: .userInteractive)
    private let lock = NSLock()

    // Output
    private var writer: AVAssetWriter!
    private var videoIn: AVAssetWriterInput!
    private var audioIn: AVAssetWriterInput!
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor!
    private var audioFormat: CMAudioFormatDescription?
    private var startWall = Date()
    private var frameIndex: Int64 = 0
    private var samplesOut: Int64 = 0
    private var timer: DispatchSourceTimer?
    private(set) var initSegment: Data?
    private var segments: [Segment] = []
    private var nextSeq = 0
    private var segmentStart = 0.0

    // Picture
    private let device: MTLDevice
    private let renderer: RetroRenderer
    private var textureCache: CVMetalTextureCache?
    private var lastPicture: CVPixelBuffer?

    // Source
    private var fetcher: TVCastFetcher?
    private var decoder: TVCastDecoder?
    private var frames: [TVCastDecoder.Frame] = []
    private var sounds: [TVCastDecoder.Sound] = []
    private var offset: Double?   // host seconds → source seconds
    private var generation = 0
    private(set) var switches: [Switch] = []
    private var wanted = 0, switchCount = 0, playingSwitch = 0
    private(set) var status = "Starting"
    var log: ((String) -> Void)?

    init(channels: [Channel], start: Int, preset: String) throws {
        guard let d = MTLCreateSystemDefaultDevice() else { throw NSError(domain: "TVCast", code: 1, userInfo: [NSLocalizedDescriptionKey: "No Metal"]) }
        device = d
        renderer = try RetroRenderer(device: d)
        try renderer.loadShader(named: preset)
        renderer.intensity = AppSettings.shared.defaultIntensity
        renderer.vignetteIntensity = AppSettings.shared.vignetteIntensity
        self.channels = channels
        index = start
        wanted = start
        super.init()
        CVMetalTextureCacheCreate(nil, nil, d, nil, &textureCache)
    }

    func start() {
        writer = AVAssetWriter(contentType: UTType(AVFileType.mp4.rawValue)!)
        writer.outputFileTypeProfile = .mpeg4AppleHLS
        writer.preferredOutputSegmentInterval = CMTime(seconds: 1, preferredTimescale: 1)
        writer.initialSegmentStartTime = .zero
        writer.delegate = self
        videoIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Self.width, AVVideoHeightKey: Self.height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 4_000_000, AVVideoMaxKeyFrameIntervalKey: Int(Self.fps),
                                              AVVideoAllowFrameReorderingKey: false, AVVideoExpectedSourceFrameRateKey: Int(Self.fps),
                                              AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel],
        ])
        videoIn.expectsMediaDataInRealTime = true
        audioIn = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: Self.sampleRate, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 128_000,
        ])
        audioIn.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoIn, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: Self.width,
            kCVPixelBufferHeightKey as String: Self.height, kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:],
        ])
        writer.add(videoIn); writer.add(audioIn)
        CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: TVCastDecoder.outFormat.streamDescription, layoutSize: 0, layout: nil,
                                       magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &audioFormat)
        guard writer.startWriting() else { status = "Encoder: \(writer.error?.localizedDescription ?? "?")"; log?(status); return }
        writer.startSession(atSourceTime: .zero)
        startWall = Date()
        tune(index, reason: "start")
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        t.schedule(deadline: .now(), repeating: 1 / Self.fps, leeway: .milliseconds(2))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    func stop() {
        timer?.cancel(); timer = nil
        fetcher?.stop(); fetcher = nil
        queue.async { [writer] in writer?.cancelWriting() }
    }

    /// One station on or back; the latest request wins. Returns the switch's id and station.
    @discardableResult func step(_ d: Int) -> (id: Int, name: String) { tune(wanted + d, reason: "switch") }

    @discardableResult func tune(_ i: Int, reason: String) -> (id: Int, name: String) {
        lock.lock()
        wanted = (i % channels.count + channels.count) % channels.count
        switchCount += 1
        let target = wanted, id = switchCount, ch = channels[target]
        switches.append(Switch(id: id, name: ch.name, requested: Date())); if switches.count > 50 { switches.removeFirst() }
        lock.unlock()
        queue.async { [self] in
            index = target
            playingSwitch = id
            generation += 1
            let gen = generation
            fetcher?.stop()
            frames.removeAll(); sounds.removeAll(); offset = nil
            status = "Tuning \(ch.name)"
            log?("tune \(reason) → \(ch.name)")
            let dec = TVCastDecoder()
            dec.onFrame = { [weak self] f in self?.queue.async { if self?.generation == gen { self?.frames.append(f) } } }
            dec.onSound = { [weak self] s in self?.queue.async { if self?.generation == gen { self?.sounds.append(s) } } }
            decoder = dec
            let f = TVCastFetcher(url: ch.url)
            f.onSegment = { [weak self] data in self?.queue.async { if self?.generation == gen { dec.feed(segment: data) } } }
            f.onError = { [weak self] e in self?.queue.async { if self?.generation == gen { self?.status = "\(ch.name): \(e)"; self?.log?("error \(ch.name): \(e)") } } }
            fetcher = f
            f.start()
        }
        return (id, ch.name)
    }

    var current: String { lock.lock(); defer { lock.unlock() }; return channels[wanted].name }

    func recentSwitches() -> [Switch] { lock.lock(); defer { lock.unlock() }; return switches }

    // MARK: Clock

    private func tick() {
        guard writer.status == .writing else { return }
        let now = CFAbsoluteTimeGetCurrent()
        frames.sort { $0.pts < $1.pts }
        sounds.sort { $0.pts < $1.pts }
        // A station starts once a second of it waits, so its first picture is not followed by a stall.
        if offset == nil, let dec = decoder, let first = dec.videoStart, let last = dec.videoEnd, last - first >= 1 {
            offset = first - now - 0.3   // the decoder gets 0.3 s head start
            sounds.removeAll { $0.pts < first - 0.02 }
        }
        if let offset { decoder?.decodeVideo(until: now + offset + 0.4) }
        var picked: TVCastDecoder.Frame?
        if let offset {
            let src = now + offset
            while let f = frames.first, f.pts <= src { picked = f; frames.removeFirst() }
            if frames.isEmpty, picked == nil, sounds.isEmpty { status = "Waiting for \(current)" }
        }
        let t = CMTime(value: frameIndex, timescale: CMTimeScale(Self.fps))
        if let picked {
            if lastPicture == nil || status.hasPrefix("Tuning") || status.hasPrefix("Waiting") {
                status = "Live \(current)"
                let wall = startWall.addingTimeInterval(Double(frameIndex) / Self.fps)
                lock.lock()
                if let i = switches.firstIndex(where: { $0.id == playingSwitch }), switches[i].firstPicture == nil { switches[i].firstPicture = wall; log?(String(format: "first picture of %@ after %.0f ms on the Mac", switches[i].name, wall.timeIntervalSince(switches[i].requested) * 1000)) }
                lock.unlock()
            }
            render(picked.pixels)
        }
        if videoIn.isReadyForMoreMediaData, let out = lastPicture { adaptor.append(out, withPresentationTime: t) }
        frameIndex += 1
        audio(until: Int64((Double(frameIndex) / Self.fps * Self.sampleRate).rounded()), src: offset.map { now + $0 })
    }

    private func render(_ source: CVPixelBuffer) {
        guard let pool = adaptor.pixelBufferPool, let cache = textureCache else { return }
        var out: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out)
        guard let out, let src = texture(source, cache), let dst = texture(out, cache) else { return }
        renderer.renderToTexture(sourceTexture: src, target: dst, viewportSize: CGSize(width: Self.width, height: Self.height))
        lastPicture = out
    }

    private func texture(_ pb: CVPixelBuffer, _ cache: CVMetalTextureCache) -> MTLTexture? {
        var t: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(nil, cache, pb, nil, .bgra8Unorm, CVPixelBufferGetWidth(pb), CVPixelBufferGetHeight(pb), 0, &t)
        return t.flatMap(CVMetalTextureGetTexture)
    }

    /// Sound up to `target` output samples: the station's PCM where it is due, else silence.
    private func audio(until target: Int64, src: Double?) {
        while samplesOut < target {
            var chunk: AVAudioPCMBuffer?
            if let src {
                sounds.removeAll { $0.pts + Double($0.pcm.frameLength) / Self.sampleRate < src - 0.2 }   // too late to play
                if let s = sounds.first, s.pts <= src + 0.3 { chunk = s.pcm; sounds.removeFirst() }
            }
            let pcm = chunk ?? silence(Int(min(target - samplesOut, 1024)))
            guard let pcm, appendAudio(pcm) else { return }
        }
    }

    private func silence(_ n: Int) -> AVAudioPCMBuffer? {
        let b = AVAudioPCMBuffer(pcmFormat: TVCastDecoder.outFormat, frameCapacity: AVAudioFrameCount(n))
        b?.frameLength = AVAudioFrameCount(n)   // zero-filled
        if let b { for c in 0..<2 { memset(b.floatChannelData![c], 0, n * 4) } }
        return b
    }

    private func appendAudio(_ pcm: AVAudioPCMBuffer) -> Bool {
        guard audioIn.isReadyForMoreMediaData, let audioFormat else { samplesOut += Int64(pcm.frameLength); return true }
        var sample: CMSampleBuffer?
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: CMTimeScale(Self.sampleRate)),
                                        presentationTimeStamp: CMTime(value: samplesOut, timescale: CMTimeScale(Self.sampleRate)), decodeTimeStamp: .invalid)
        guard CMSampleBufferCreate(allocator: kCFAllocatorDefault, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil,
                                   formatDescription: audioFormat, sampleCount: CMItemCount(pcm.frameLength), sampleTimingEntryCount: 1,
                                   sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &sample) == noErr,
              let sample,
              CMSampleBufferSetDataBufferFromAudioBufferList(sample, blockBufferAllocator: kCFAllocatorDefault, blockBufferMemoryAllocator: kCFAllocatorDefault,
                                                             flags: 0, bufferList: pcm.audioBufferList) == noErr else { return false }
        audioIn.append(sample)
        samplesOut += Int64(pcm.frameLength)
        return true
    }

    // MARK: Segments

    func assetWriter(_ writer: AVAssetWriter, didOutputSegmentData data: Data, segmentType: AVAssetSegmentType, segmentReport: AVAssetSegmentReport?) {
        lock.lock(); defer { lock.unlock() }
        if segmentType == .initialization { initSegment = data; return }
        let d = segmentReport?.trackReports.first { $0.mediaType == .video }?.duration.seconds ?? 1
        segments.append(Segment(seq: nextSeq, data: data, duration: d, wall: startWall.addingTimeInterval(segmentStart)))
        segmentStart += d
        nextSeq += 1
        if segments.count > 12 { segments.removeFirst() }   // a short ring, no recording
    }

    func segment(_ seq: Int) -> Data? { lock.lock(); defer { lock.unlock() }; return segments.first { $0.seq == seq }?.data }

    /// The live playlist, each address carrying the session's key.
    func playlist(key: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        guard initSegment != nil, let first = segments.suffix(6).first else { return nil }
        let shown = segments.suffix(6)
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var s = "#EXTM3U\n#EXT-X-VERSION:7\n#EXT-X-TARGETDURATION:\(Int(ceil(shown.map(\.duration).max() ?? 1)))\n"
        s += "#EXT-X-MEDIA-SEQUENCE:\(first.seq)\n#EXT-X-INDEPENDENT-SEGMENTS\n#EXT-X-MAP:URI=\"init.mp4?k=\(key)\"\n"
        for seg in shown {
            s += "#EXT-X-PROGRAM-DATE-TIME:\(iso.string(from: seg.wall))\n#EXTINF:\(String(format: "%.3f", seg.duration)),\nseg/\(seg.seq).m4s?k=\(key)\n"
        }
        return s
    }
}

/// Follows a station's live playlist and hands over each new transport-stream segment once, in order.
final class TVCastFetcher {
    var onSegment: ((Data) -> Void)?
    var onError: ((String) -> Void)?
    private let url: URL
    private var media: URL?
    private var lastSeq = -1
    private var stopped = false
    private let session = URLSession(configuration: .ephemeral)

    init(url: URL) { self.url = url }
    func stop() { stopped = true; session.invalidateAndCancel() }
    func start() { poll(first: true) }

    private func poll(first: Bool) {
        guard !stopped else { return }
        let target = media ?? url
        session.dataTask(with: target) { [weak self] data, response, error in
            guard let self, !self.stopped else { return }
            let base = response?.url ?? target   // after redirects, as Pluto's jmp2.uk links use
            guard let data, let text = String(data: data, encoding: .utf8), text.hasPrefix("#EXTM3U") else {
                self.onError?(error?.localizedDescription ?? "no playlist"); return self.again(4)
            }
            let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
            if lines.contains(where: { $0.hasPrefix("#EXT-X-STREAM-INF") }) {   // a master: the variant nearest 720p
                var best: (URL, Int)?
                for (i, l) in lines.enumerated() where l.hasPrefix("#EXT-X-STREAM-INF") && i + 1 < lines.count {
                    let h = l.range(of: "RESOLUTION=\\d+x(\\d+)", options: .regularExpression).flatMap { Int(l[$0].split(separator: "x").last ?? "") } ?? 0
                    guard let u = URL(string: lines[i + 1], relativeTo: base)?.absoluteURL else { continue }
                    if best == nil || abs(h - 720) < abs(best!.1 - 720) { best = (u, h) }
                }
                guard let best else { self.onError?("no variant"); return }
                self.media = best.0
                return self.poll(first: first)
            }
            if lines.contains(where: { $0.hasPrefix("#EXT-X-MAP") }) { self.onError?("fMP4 segments are not supported in this proof"); return }
            if lines.contains(where: { $0.hasPrefix("#EXT-X-KEY") && !$0.contains("METHOD=NONE") }) { self.onError?("encrypted: Mac only"); return }
            let seq0 = lines.first { $0.hasPrefix("#EXT-X-MEDIA-SEQUENCE:") }.flatMap { Int($0.dropFirst(22)) } ?? 0
            let uris = lines.filter { !$0.isEmpty && !$0.hasPrefix("#") }
            let duration = lines.first { $0.hasPrefix("#EXT-X-TARGETDURATION:") }.flatMap { Double($0.dropFirst(22)) } ?? 6
            // On tuning in, the last two segments, so play starts near the live edge with a little in hand.
            let from = first ? max(0, uris.count - 2) : 0
            let new = uris.enumerated().filter { $0.offset >= from && seq0 + $0.offset > self.lastSeq }
            let list = new.compactMap { e in URL(string: e.element, relativeTo: base).map { (seq0 + e.offset, $0.absoluteURL) } }
            self.download(list) { self.again(max(1, duration / 2)) }
        }.resume()
    }

    private func download(_ list: [(Int, URL)], then: @escaping () -> Void) {
        guard let (seq, u) = list.first, !stopped else { return then() }
        session.dataTask(with: u) { [weak self] data, _, _ in
            guard let self, !self.stopped else { return }
            if let data { self.lastSeq = seq; self.onSegment?(data) }
            self.download(Array(list.dropFirst()), then: then)
        }.resume()
    }

    private func again(_ s: Double) {
        DispatchQueue.global().asyncAfter(deadline: .now() + s) { [weak self] in self?.poll(first: false) }
    }
}
