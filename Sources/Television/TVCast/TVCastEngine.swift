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
    struct Channel {
        let name: String; let url: URL
        /// shortcut: a link without .m3u8 counts as a direct radio stream; M3U/PLS lists and audio-only HLS come later.
        var isRadio: Bool { !url.absoluteString.lowercased().contains(".m3u8") }
    }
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
    private var startHost = 0.0   // CFAbsoluteTime of output frame 0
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
    private var radio: TVCastRadio?
    private var isRadio = false
    /// projectM's library; without it radio stations play sound behind the last picture.
    var projectMLibrary: String?
    private lazy var visualizer: TVCastVisualizer? = projectMLibrary.flatMap { path in TVCastVisualizer(library: path) { [weak self] in self?.log?($0) } }
    private var decoder: TVCastDecoder?
    private var frames: [TVCastDecoder.Frame] = []
    private var sounds: [TVCastDecoder.Sound] = []
    private var offset: Double?   // host seconds → source seconds
    private var generation = 0
    private(set) var switches: [Switch] = []
    private var wanted = 0, switchCount = 0, playingSwitch = 0
    private(set) var status = "Starting"
    private(set) var shader = ""
    var log: ((String) -> Void)?

    init(channels: [Channel], start: Int, preset: String) throws {
        guard let d = MTLCreateSystemDefaultDevice() else { throw NSError(domain: "TVCast", code: 1, userInfo: [NSLocalizedDescriptionKey: "No Metal"]) }
        device = d
        renderer = try RetroRenderer(device: d)
        try renderer.loadShader(named: preset)
        shader = preset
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
        startHost = CFAbsoluteTimeGetCurrent()
        tune(index, reason: "start")
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        t.schedule(deadline: .now(), repeating: 1 / Self.fps, leeway: .milliseconds(2))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    /// Frees source, decoder, encoder and segments; the timer's queue does it, so no tick runs halfway.
    func stop() {
        queue.async { [self] in
            timer?.cancel(); timer = nil
            generation += 1
            fetcher?.stop(); fetcher = nil
            radio?.stop(); radio = nil
            decoder = nil; frames.removeAll(); sounds.removeAll()
            writer?.cancelWriting()
            lock.lock(); segments.removeAll(); lock.unlock()
            status = "Stopped"
        }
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
            fetcher?.stop(); fetcher = nil
            radio?.stop(); radio = nil
            frames.removeAll(); sounds.removeAll(); offset = nil
            isRadio = ch.isRadio
            status = "Tuning \(ch.name)"
            log?("tune \(reason) → \(ch.name)")
            let sound: (TVCastDecoder.Sound) -> Void = { [weak self] s in self?.queue.async { if self?.generation == gen { self?.sounds.append(s) } } }
            let failed: (String) -> Void = { [weak self] e in self?.queue.async { if self?.generation == gen { self?.status = "\(ch.name): \(e)"; self?.log?("error \(ch.name): \(e)") } } }
            if isRadio {
                decoder = nil
                if visualizer == nil { log?("radio without projectM") }
                let r = TVCastRadio(url: ch.url)
                r.onSound = sound
                r.onError = failed
                radio = r
                r.start()
                return
            }
            let dec = TVCastDecoder()
            dec.onFrame = { [weak self] f in self?.queue.async { if self?.generation == gen { self?.frames.append(f) } } }
            dec.onSound = sound
            decoder = dec
            let f = TVCastFetcher(url: ch.url)
            f.onSegment = { [weak self] p in self?.queue.async { if self?.generation == gen { dec.feed(segment: p.data, track: p.track, discontinuity: p.discontinuity, date: p.date) } } }
            f.onError = failed
            fetcher = f
            f.start()
        }
        return (id, ch.name)
    }

    /// The next or previous shader of `list`; on a shader that fails to load the old one stays (Lastenheft 67, 3).
    func stepShader(_ d: Int, in list: [String]) {
        queue.async { [self] in
            let i = list.firstIndex(of: shader) ?? -1
            for k in 1...list.count {
                let next = list[((i + d * k) % list.count + list.count) % list.count]
                do { try renderer.loadShader(named: next); shader = next; log?("shader → \(next)"); return }
                catch { log?("shader \(next) failed: \(error)") }
            }
        }
    }

    var current: String { lock.lock(); defer { lock.unlock() }; return channels[wanted].name }

    func recentSwitches() -> [Switch] { lock.lock(); defer { lock.unlock() }; return switches }

    // MARK: Clock

    private func tick() {
        guard writer.status == .writing else { return }
        // The output's own clock: frame n is due at startHost + n / fps, picture and sound alike.
        let now = startHost + Double(frameIndex) / Self.fps
        frames.sort { $0.pts < $1.pts }
        sounds.sort { $0.pts < $1.pts }
        // A station starts once a second of it waits, so its first picture is not followed by a stall.
        if offset == nil, isRadio, let first = sounds.first, let last = sounds.last, last.pts - first.pts >= 1 {
            offset = first.pts - now
        }
        if offset == nil, let dec = decoder, let first = dec.videoStart, let last = dec.videoEnd, last - first >= 1 {
            offset = first - now - 0.3   // the decoder gets 0.3 s head start
        }
        if let offset { decoder?.decodeVideo(until: now + offset + 0.4) }
        var picked: CVPixelBuffer?
        if offset != nil, isRadio, let v = visualizer { v.render(); picked = v.pixels }
        if let offset, !isRadio {
            let src = now + offset
            while let f = frames.first, f.pts <= src + 0.5 / Self.fps { picked = f.pixels; frames.removeFirst() }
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
            render(picked)
        }
        if videoIn.isReadyForMoreMediaData, let out = lastPicture { adaptor.append(out, withPresentationTime: t) }
        frameIndex += 1
        audio(until: Int64((Double(frameIndex) / Self.fps * Self.sampleRate).rounded()))
        // A late tick must not slow the output below real time, or the receiver stalls.
        let lag = CFAbsoluteTimeGetCurrent() - (startHost + Double(frameIndex) / Self.fps)
        if lag > 2 / Self.fps, lag < 1 { tick() }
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

    /// Sound up to `target` output samples. Each station chunk goes exactly where its timestamp
    /// falls on the output clock, the same clock that places the pictures; gaps are silence,
    /// chunks that are already past are dropped or cut.
    private func audio(until target: Int64) {
        let tolerance: Int64 = 240   // 5 ms
        while samplesOut < target {
            guard let offset, let s = sounds.first else { if !append(silence(Int(target - samplesOut))) { return }; continue }
            let at = Int64(((s.pts - offset - startHost) * Self.sampleRate).rounded())
            let n = Int64(s.pcm.frameLength)
            if at + n <= samplesOut { sounds.removeFirst(); continue }   // too late to play
            if at > samplesOut + tolerance {
                if at >= target { if !append(silence(Int(target - samplesOut))) { return }; continue }
                if !append(silence(Int(at - samplesOut))) { return }
                continue
            }
            sounds.removeFirst()
            let skip = samplesOut - at > tolerance ? Int(samplesOut - at) : 0
            guard let pcm = skip > 0 ? Self.cut(s.pcm, from: skip) : s.pcm, append(pcm) else { return }
            if isRadio { visualizer?.add(pcm) }
        }
    }

    private func append(_ pcm: AVAudioPCMBuffer?) -> Bool { pcm.map(appendAudio) ?? false }

    private static func cut(_ pcm: AVAudioPCMBuffer, from start: Int) -> AVAudioPCMBuffer? {
        let n = Int(pcm.frameLength) - start
        guard n > 0, let b = AVAudioPCMBuffer(pcmFormat: pcm.format, frameCapacity: AVAudioFrameCount(n)) else { return nil }
        b.frameLength = AVAudioFrameCount(n)
        for c in 0..<Int(pcm.format.channelCount) { memcpy(b.floatChannelData![c], pcm.floatChannelData![c] + start, n * 4) }
        return b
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
