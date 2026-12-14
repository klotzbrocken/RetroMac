import AVFoundation
import CoreImage
import Metal
import UniformTypeIdentifiers

/// One RetroMac TV output for the feasibility proof (Lastenheft 67, 8): a station fetched and
/// decoded on the Mac, played out on its own clock through a RetroMac shader into H.264 and AAC,
/// cut into fragmented-MP4 HLS segments in memory. Switching stations keeps the output's
/// timeline: the last picture holds and sound is silent until the new station's first picture.
/// The Mac composes the set (Lastenheft 67, 12.3): the picture goes through the shader at the
/// size it takes in the front's opening, the front's PNG lies over it, and only the front is
/// encoded, sized to the receiver's area. A new size or front starts a new encoder; the
/// playlist marks it as a discontinuity with its own initialisation, station and sound go on.
///
/// shortcut: 25 fps, the renderer's synchronous wait per frame on this queue, MPEG-TS stations
/// with muxed H.264 and AAC-LC only, and square source pixels; the product needs the
/// asynchronous export path of section 10.2.
final class TVCastEngine: NSObject, AVAssetWriterDelegate {
    struct Channel {
        let name: String; let url: URL
        /// shortcut: a link without .m3u8 counts as a direct radio stream; M3U/PLS lists and audio-only HLS come later.
        var isRadio: Bool { !url.absoluteString.lowercased().contains(".m3u8") }
    }
    /// Low-Latency HLS (Lastenheft 67, 10): the encoder hands out parts of about a quarter second;
    /// a segment gathers them from one keyframe until about a second is full.
    struct Part { let data: Data; let duration: Double; let independent: Bool }
    struct Segment {
        let seq: Int; let map: Int; let disc: Int; let wall: Date; var parts: [Part]; var closed = false
        var duration: Double { parts.reduce(0) { $0 + $1.duration } }
    }
    static let partTarget = 0.25
    /// The encoded picture: the whole front (or the bare screen), and its opening in output pixels, top-left origin.
    struct Layout: Equatable { var size: CGSize; var family: TVBezel.Family?; var orientation: TVBezel.Orientation; var opening: CGRect }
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
    private var inits: [Int: Data] = [:]   // per encoder
    private var maps: [ObjectIdentifier: Int] = [:]
    private var mapCount = 0
    private var segments: [Segment] = []
    private var nextSeq = 0
    private var segmentStart = 0.0

    // Picture
    private let device: MTLDevice
    private let renderer: RetroRenderer
    private var textureCache: CVMetalTextureCache?
    private var lastPicture: CVPixelBuffer?
    private var lastSource: CVPixelBuffer?
    private var media: MTLTexture?
    private lazy var ci = CIContext(mtlDevice: device, options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull(), .cacheIntermediates: false])

    // Set (Lastenheft 67, 12): the receiver's usable area in device pixels, its choice and the Mac's theme.
    /// The fronts' PNGs, named like "Living-Room-L.png"; without them every set is Screen Only.
    static var bezelFolder: URL?
    private var area = CGSize(width: 1280, height: 720)
    private(set) var choice = "auto"   // "auto", a TVBezel.Family raw value or "screen"
    private var themeID: String?
    private var orientation: TVBezel.Orientation?
    private(set) var layout = Layout(size: CGSize(width: 1280, height: 720), family: nil, orientation: .landscape, opening: CGRect(x: 0, y: 0, width: 1280, height: 720))
    private var bezel: CIImage?
    private(set) var look = ""
    private(set) var videoHeight = 0

    // Source
    /// The station, shared with every other output tuned to it.
    private var source: TVCastSource?
    private var sourceToken = 0
    private var sourceCursor = 0   // the last picture or sound taken from the source
    private var isRadio = false
    /// projectM's library; without it radio stations play sound behind the last picture.
    var projectMLibrary: String?
    private lazy var visualizer: TVCastVisualizer? = projectMLibrary.flatMap { path in TVCastVisualizer(library: path) { [weak self] in self?.log?($0) } }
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
        intensity = renderer.intensity
        renderer.vignetteIntensity = AppSettings.shared.vignetteIntensity
        self.channels = channels
        index = start
        wanted = start
        super.init()
        CVMetalTextureCacheCreate(nil, nil, d, nil, &textureCache)
    }

    func start() {
        layout = makeLayout()
        loadBezel()
        guard openWriter() else { return }
        startWall = Date()
        startHost = CFAbsoluteTimeGetCurrent()
        tune(index, reason: "start")
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        t.schedule(deadline: .now(), repeating: 1 / Self.fps, leeway: .milliseconds(2))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    /// A new encoder for the current layout, starting at the output's current frame.
    private func openWriter() -> Bool {
        let old = writer
        let w = Int(layout.size.width), h = Int(layout.size.height)
        let start = CMTime(value: frameIndex, timescale: CMTimeScale(Self.fps))
        writer = AVAssetWriter(contentType: UTType(AVFileType.mp4.rawValue)!)
        writer.outputFileTypeProfile = .mpeg4AppleHLS
        writer.preferredOutputSegmentInterval = CMTime(seconds: Self.partTarget, preferredTimescale: 1000)
        writer.initialSegmentStartTime = start
        writer.delegate = self
        videoIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: w * h * 9 / 2, AVVideoMaxKeyFrameIntervalKey: Int(Self.fps),
                                              AVVideoAllowFrameReorderingKey: false, AVVideoExpectedSourceFrameRateKey: Int(Self.fps),
                                              AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel],
        ])
        videoIn.expectsMediaDataInRealTime = true
        audioIn = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: Self.sampleRate, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 128_000,
        ])
        audioIn.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoIn, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: w,
            kCVPixelBufferHeightKey as String: h, kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:],
        ])
        writer.add(videoIn); writer.add(audioIn)
        CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: TVCastDecoder.outFormat.streamDescription, layoutSize: 0, layout: nil,
                                       magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &audioFormat)
        lock.lock(); mapCount += 1; maps[ObjectIdentifier(writer)] = mapCount; lock.unlock()
        guard writer.startWriting() else { status = "Encoder: \(writer.error?.localizedDescription ?? "?")"; log?(status); return false }
        writer.startSession(atSourceTime: start)
        old?.finishWriting { _ = old }   // its last segment still arrives
        return true
    }

    // MARK: Set

    func setArea(_ size: CGSize) { queue.async { [self] in area = size; relayout() } }
    func setChoice(_ c: String) { queue.async { [self] in choice = c; relayout() } }
    func setTheme(_ id: String?) { queue.async { [self] in guard id != themeID else { return }; themeID = id; relayout() } }

    private func relayout() {
        let next = makeLayout()
        guard next != layout, writer != nil else { return }
        layout = next
        loadBezel()
        lastPicture = nil
        guard openWriter() else { return }
        if let s = lastSource { render(s) }   // the old picture in the new set until the next one
        log?("set → \(look), \(Int(next.size.width)) × \(Int(next.size.height))")
    }

    /// Family by choice or theme, view by the area (with TVBezel's hysteresis), output size by the
    /// area in device pixels, at most about 1080p of pixels and never below 320 wide; even sides.
    private func makeLayout() -> Layout {
        let family: TVBezel.Family? = Self.bezelFolder == nil || choice == "screen" ? nil : TVBezel.Family(rawValue: choice) ?? TVBezel.family(for: themeID)
        guard let family else {
            look = "Screen Only"
            return Layout(size: CGSize(width: Self.width, height: Self.height), family: nil, orientation: .landscape, opening: CGRect(x: 0, y: 0, width: Self.width, height: Self.height))
        }
        let o = TVBezel.orientation(for: area, current: orientation, family: family)
        orientation = o
        let f = TVBezel.front(family, o)
        var k = min(area.width / f.size.width, area.height / f.size.height, 1920 / f.size.width, 1440 / f.size.height, (1920 * 1080 / (f.size.width * f.size.height)).squareRoot())
        k = max(k, 320 / f.size.width)
        let size = CGSize(width: (f.size.width * k / 2).rounded() * 2, height: (f.size.height * k / 2).rounded() * 2)
        let sx = size.width / f.size.width, sy = size.height / f.size.height
        look = (choice == "auto" ? "Auto · " : "") + family.rawValue + (o == .portrait ? " · hoch" : " · quer")
        return Layout(size: size, family: family, orientation: o,
                      opening: CGRect(x: f.opening.minX * sx, y: f.opening.minY * sy, width: f.opening.width * sx, height: f.opening.height * sy))
    }

    /// The active front, scaled once to the output into a pixel buffer, so no frame decodes a PNG.
    private func loadBezel() {
        bezel = nil
        guard let family = layout.family, let folder = Self.bezelFolder else { return }
        let name = family.rawValue.replacingOccurrences(of: " ", with: "-") + (layout.orientation == .portrait ? "-P.png" : "-L.png")
        guard let png = CIImage(contentsOf: folder.appendingPathComponent(name)) else { log?("no front \(name)"); return }
        let sy = layout.size.height / png.extent.height, sx = layout.size.width / png.extent.width
        let scaled = png.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: sy, kCIInputAspectRatioKey: sx / sy])
        var pb: CVPixelBuffer?
        CVPixelBufferCreate(nil, Int(layout.size.width), Int(layout.size.height), kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pb)
        guard let pb else { return }
        ci.render(scaled, to: pb, bounds: CGRect(origin: .zero, size: layout.size), colorSpace: nil)
        bezel = CIImage(cvPixelBuffer: pb)
    }

    /// Frees source, decoder, encoder and segments; the timer's queue does it, so no tick runs halfway.
    func stop() {
        queue.async { [self] in
            timer?.cancel(); timer = nil
            generation += 1
            source?.detach(sourceToken); source = nil
            frames.removeAll(); sounds.removeAll()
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
            source?.detach(sourceToken)
            frames.removeAll(); sounds.removeAll(); offset = nil
            isRadio = ch.isRadio
            visualsOnVideo = false   // a video station shows its video again (P21)
            status = "Tuning \(ch.name)"
            log?("tune \(reason) → \(ch.name)")
            if isRadio, visualizer == nil { log?("radio without projectM") }
            sourceCursor = 0
            (source, sourceToken) = TVCastSource.attach(ch.url, isRadio: ch.isRadio) { [weak self] e in
                self?.queue.async { if let self, self.generation == gen { self.status = "\(ch.name): \(e)"; self.log?("error \(ch.name): \(e)") } }
            }
        }
        return (id, ch.name)
    }

    /// A chosen shader; one that fails to load leaves the old one (Lastenheft 67, 3).
    func setShader(_ name: String) {
        queue.async { [self] in
            do { if name != "off" { try renderer.loadShader(named: name) }; shader = name; log?("shader → \(name)") }
            catch { log?("shader \(name) failed: \(error)") }
            if let s = lastSource { render(s) }
        }
    }
    func setIntensity(_ v: Float) { queue.async { [self] in renderer.intensity = v; intensity = v; if let s = lastSource { render(s) } } }
    /// The session's own level (0 to 1); MilkDrop still hears the station before it.
    func setVolume(_ v: Float) { queue.async { [self] in volume = v } }
    private(set) var intensity: Float = 1

    // Music (Lastenheft 67, 4): MilkDrop on radio, and on a video station only when asked for.
    private(set) var visualsOnVideo = false
    private(set) var visualAuto = true
    private var visualSince = Date()
    var showsVisuals: Bool { isRadio || visualsOnVideo }
    var visualIndex: Int { visualizer?.profile ?? 0 }

    /// The output as it is sent (set and picture), scaled to `width` for the Mac's preview; no extra decoding.
    func preview(width: CGFloat) -> CGImage? {
        queue.sync {
            guard let pb = lastPicture else { return nil }
            let image = CIImage(cvPixelBuffer: pb)
            let k = width / max(1, image.extent.width)
            return ci.createCGImage(image.transformed(by: CGAffineTransform(scaleX: k, y: k)), from: CGRect(x: 0, y: 0, width: (image.extent.width * k).rounded(), height: (image.extent.height * k).rounded()),
                                    format: .BGRA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        }
    }
    var visualName: String? { showsVisuals ? visualizer.map { TVCastVisualizer.profiles[$0.profile].name } : nil }
    func nextVisual() { queue.async { [self] in visualizer?.show((visualizer?.profile ?? 0) + 1); visualSince = Date() } }
    func showVisual(_ i: Int) { queue.async { [self] in visualizer?.show(i); visualSince = Date() } }
    func setVisualAuto(_ on: Bool) { queue.async { [self] in visualAuto = on; visualSince = Date() } }
    func setVisualsOnVideo(_ on: Bool) { queue.async { [self] in visualsOnVideo = on && !isRadio } }
    private(set) var volume: Float = 1

    var wantedIndex: Int { lock.lock(); defer { lock.unlock() }; return wanted }

    var current: String { lock.lock(); defer { lock.unlock() }; return channels[wanted].name }

    func recentSwitches() -> [Switch] { lock.lock(); defer { lock.unlock() }; return switches }

    // MARK: Clock

    private func tick() {
        guard writer.status == .writing else { return }
        // The output's own clock: frame n is due at startHost + n / fps, picture and sound alike.
        let now = startHost + Double(frameIndex) / Self.fps
        // Pictures and sound are taken from the shared source once per frame, not handed over one by one.
        if let (f, s) = source?.take(after: &sourceCursor) { frames += f; sounds += s }
        frames.sort { $0.pts < $1.pts }
        sounds.sort { $0.pts < $1.pts }
        // A station starts once a second of it waits, so its first picture is not followed by a stall.
        if offset == nil { offset = source?.offset }   // the station's clock, shared with every output on it
        if offset != nil { source?.decode(until: now) }
        var picked: CVPixelBuffer?
        if let offset, !isRadio {
            let src = now + offset
            while let f = frames.first, f.pts <= src + 0.5 / Self.fps { picked = f.pixels; frames.removeFirst() }
            if frames.isEmpty, picked == nil, sounds.isEmpty { status = "Waiting for \(current)" }
        }
        if offset != nil, showsVisuals, let v = visualizer {
            // Auto: another profile every 45 seconds, blended; Lock keeps the current one.
            if visualAuto, Date().timeIntervalSince(visualSince) >= 45 { v.show(v.profile + 1); visualSince = Date() }
            v.render(); picked = v.pixels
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

    /// The shader at the size the picture takes in the opening (kept whole, dark around it), then the front over it.
    private func render(_ source: CVPixelBuffer) {
        lastSource = source
        guard let pool = adaptor.pixelBufferPool, let cache = textureCache, let src = texture(source, cache) else { return }
        let f = TVBezel.fit(aspect: CGFloat(src.width) / CGFloat(src.height), in: layout.opening)
        let fit = CGRect(x: f.minX.rounded(), y: f.minY.rounded(), width: max(2, f.width.rounded()), height: max(2, f.height.rounded()))
        if media?.width != Int(fit.width) || media?.height != Int(fit.height) {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: Int(fit.width), height: Int(fit.height), mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .private
            media = device.makeTexture(descriptor: d)
        }
        var out: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out)
        guard let out, let media, let shaded = CIImage(mtlTexture: media, options: nil) else { return }
        let h = layout.size.height
        var image: CIImage
        if shader == "off" {   // the station as it comes, only scaled into the opening
            let pic = CIImage(cvPixelBuffer: source)
            image = pic.transformed(by: CGAffineTransform(scaleX: fit.width / pic.extent.width, y: fit.height / pic.extent.height)
                .concatenating(CGAffineTransform(translationX: fit.minX, y: h - fit.maxY)))
        } else {
            renderer.renderToTexture(sourceTexture: src, target: media, viewportSize: fit.size)
            // Core Image counts rows from the bottom, Metal from the top.
            image = shaded.transformed(by: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: fit.minX, ty: h - fit.minY))
        }
        if let bezel { image = bezel.composited(over: image) }
        image = image.composited(over: CIImage(color: .black).cropped(to: CGRect(origin: .zero, size: layout.size)))
        ci.render(image, to: out, bounds: CGRect(origin: .zero, size: layout.size), colorSpace: nil)
        lastPicture = out
        videoHeight = Int(fit.height)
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
            guard let pcm = skip > 0 ? Self.cut(s.pcm, from: skip) : s.pcm else { return }
            if showsVisuals { visualizer?.add(pcm) }
            // The chunk is shared with the other outputs on this station: the level goes on a copy.
            if volume < 1, let quiet = Self.cut(pcm, from: 0) {
                for c in 0..<Int(quiet.format.channelCount) { let d = quiet.floatChannelData![c]; for k in 0..<Int(quiet.frameLength) { d[k] *= volume * volume } }
                guard append(quiet) else { return }
            } else { guard append(pcm) else { return } }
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

    /// Called after every part, so held playlist and part requests are answered at once.
    var onPart: (() -> Void)?

    func assetWriter(_ writer: AVAssetWriter, didOutputSegmentData data: Data, segmentType: AVAssetSegmentType, segmentReport: AVAssetSegmentReport?) {
        store(writer, data, segmentType, segmentReport)
        onPart?()
    }

    private func store(_ writer: AVAssetWriter, _ data: Data, _ segmentType: AVAssetSegmentType, _ segmentReport: AVAssetSegmentReport?) {
        lock.lock(); defer { lock.unlock() }
        guard let map = maps[ObjectIdentifier(writer)] else { return }
        if segmentType == .initialization { inits[map] = data; return }
        if let last = segments.last, map < last.map { return }   // an old encoder's tail after the new one began
        let track = segmentReport?.trackReports.first { $0.mediaType == .video }
        // Before a station's first picture a part holds sound only; its length is the longest track's.
        // A track can report no valid length (NaN); only real ones count.
        let d = segmentReport?.trackReports.map(\.duration.seconds).filter { $0.isFinite && $0 > 0 }.max() ?? Self.partTarget
        let start = [track?.earliestPresentationTimeStamp.seconds, segmentReport?.trackReports.first?.earliestPresentationTimeStamp.seconds]
            .compactMap { $0 }.first { $0.isFinite } ?? segmentStart
        let part = Part(data: data, duration: d, independent: track?.firstVideoSampleInformation?.isSyncSample ?? false)
        segmentStart = start + d
        if let last = segments.last, !last.closed, last.map == map, !(part.independent && last.duration >= 0.9) {
            segments[segments.count - 1].parts.append(part)
            return
        }
        if !segments.isEmpty { segments[segments.count - 1].closed = true }
        let disc = segments.last.map { $0.map == map ? $0.disc : $0.disc + 1 } ?? 0
        segments.append(Segment(seq: nextSeq, map: map, disc: disc, wall: startWall.addingTimeInterval(start), parts: [part]))
        nextSeq += 1
        if segments.count > 12 {   // a short ring, no recording
            segments.removeFirst()
            inits = inits.filter { k, _ in k == mapCount || segments.contains { $0.map == k } }
        }
    }

    func segment(_ seq: Int) -> Data? {
        lock.lock(); defer { lock.unlock() }
        return segments.first { $0.seq == seq && $0.closed }.map { $0.parts.reduce(Data()) { $0 + $1.data } }
    }
    func part(_ seq: Int, _ i: Int) -> Data? {
        lock.lock(); defer { lock.unlock() }
        guard let s = segments.first(where: { $0.seq == seq }), i < s.parts.count else { return nil }
        return s.parts[i].data
    }
    func initSegment(_ map: Int) -> Data? { lock.lock(); defer { lock.unlock() }; return inits[map] }

    /// Whether a blocking playlist request may be answered: segment `msn` complete, or its part `part` there.
    func has(msn: Int, part: Int?) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard let last = segments.last else { return false }
        if last.seq > msn { return true }
        guard let part, last.seq == msn else { return false }
        return last.parts.count > part
    }

    /// The live playlist with parts for the last three segments and a hint for the next part,
    /// each address carrying the session's key.
    /// `lead`: where a joining player starts, in seconds before the newest part (EXT-X-START).
    func playlist(key: String, lead: Double = 1) -> String? {
        lock.lock(); defer { lock.unlock() }
        let shown = segments.suffix(6)
        guard let first = shown.first, let last = shown.last, inits[first.map] != nil else { return nil }
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        // Fixed for the whole stream: a player drops a playlist whose PART-TARGET or PART-HOLD-BACK changes.
        // Parts come out at 0.24 to 0.28 s.
        let pt = "0.300"
        var s = "#EXTM3U\n#EXT-X-VERSION:9\n#EXT-X-TARGETDURATION:\(max(1, Int(shown.filter(\.closed).map(\.duration).max()?.rounded() ?? 1)))\n"
        s += "#EXT-X-SERVER-CONTROL:CAN-BLOCK-RELOAD=YES,PART-HOLD-BACK=\(String(format: "%.3f", 3 * (Double(pt) ?? 0.25)))\n#EXT-X-PART-INF:PART-TARGET=\(pt)\n#EXT-X-START:TIME-OFFSET=-\(String(format: "%.2f", lead)),PRECISE=YES\n"
        s += "#EXT-X-MEDIA-SEQUENCE:\(first.seq)\n#EXT-X-DISCONTINUITY-SEQUENCE:\(first.disc)\n#EXT-X-INDEPENDENT-SEGMENTS\n"
        var map = -1
        for seg in shown {
            if seg.map != map {   // a new encoder: new size or front
                if map >= 0 { s += "#EXT-X-DISCONTINUITY\n" }
                s += "#EXT-X-MAP:URI=\"init/\(seg.map).mp4?k=\(key)\"\n"
                map = seg.map
            }
            s += "#EXT-X-PROGRAM-DATE-TIME:\(iso.string(from: seg.wall))\n"
            if seg.seq > last.seq - 3 {
                for (i, p) in seg.parts.enumerated() {
                    s += "#EXT-X-PART:DURATION=\(String(format: "%.3f", p.duration)),URI=\"part/\(seg.seq).\(i).m4s?k=\(key)\"\(p.independent ? ",INDEPENDENT=YES" : "")\n"
                }
            }
            if seg.closed { s += "#EXTINF:\(String(format: "%.3f", seg.duration)),\nseg/\(seg.seq).m4s?k=\(key)\n" }
        }
        let next = last.closed ? "\(last.seq + 1).0" : "\(last.seq).\(last.parts.count)"
        s += "#EXT-X-PRELOAD-HINT:TYPE=PART,URI=\"part/\(next).m4s?k=\(key)\"\n"
        return s
    }
}
