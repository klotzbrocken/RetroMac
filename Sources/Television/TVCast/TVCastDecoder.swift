import AVFoundation
import VideoToolbox

/// Turns a station's demuxed streams into pictures and sound with source timestamps: H.264
/// through VideoToolbox into Metal-ready BGRA buffers, AAC through AVAudioConverter into 48 kHz
/// stereo float PCM, the one form the encoder and later the visualizer take.
final class TVCastDecoder {
    struct Frame { let pts: Double; let pixels: CVPixelBuffer }
    struct Sound { let pts: Double; let pcm: AVAudioPCMBuffer }

    var onFrame: ((Frame) -> Void)?
    var onSound: ((Sound) -> Void)?

    static let outFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48000, channels: 2, interleaved: false)!

    private var demuxers: [Int: TSDemuxer] = [:]   // one per track: Pluto sends picture and sound apart
    private var shifts: [Int: Int64] = [:]           // per discontinuity, onto one timeline
    private var firstDate: Date?
    private var session: VTDecompressionSession?
    private var videoFormat: CMVideoFormatDescription?
    private var sps: Data?, pps: Data?
    private var audioConverter: AVAudioConverter?
    private var aacFormat: AVAudioFormat?
    private(set) var failure: String?

    /// Compressed pictures wait here and are decoded only shortly before they are due:
    /// a 6-second segment would be over 500 MB as 720p BGRA.
    private var pendingVideo: [TSDemuxer.PES] = []
    var videoStart: Double? { pendingVideo.first?.pts.map { Double($0) / 90000 } }
    var videoEnd: Double? { pendingVideo.last?.pts.map { Double($0) / 90000 } }

    /// Sound is decoded at once, pictures are queued.
    func feed(segment: Data, track: Int = 0, discontinuity: Int = 0, date: Date? = nil) {
        var d = demuxers[track] ?? TSDemuxer()
        let packets = d.feed(segment) + d.flush()
        demuxers[track] = d
        let shift = shift(for: discontinuity, date: date, first: packets.compactMap(\.pts).min())
        for raw in packets {
            let p = TSDemuxer.PES(pid: raw.pid, streamType: raw.streamType, pts: raw.pts.map { $0 + shift }, dts: raw.dts.map { $0 + shift }, data: raw.data)
            if p.streamType == 0x1B { pendingVideo.append(p) } else if p.streamType == 0x0F { audio(p) }
        }
    }

    /// Clocks jump at a discontinuity (Pluto's stitched clips); the playlist's date of the
    /// first segment of each part, from whichever track brings it first, puts the parts in line.
    /// shortcut: without dates and with discontinuities, or across the 26.5-hour PTS wrap, the
    /// clock still jumps; the engine then waits for the station again.
    private func shift(for discontinuity: Int, date: Date?, first: Int64?) -> Int64 {
        if let s = shifts[discontinuity] { return s }
        guard let first else { return 0 }
        var s: Int64 = 0
        if let date {
            firstDate = firstDate ?? date
            s = Int64(date.timeIntervalSince(firstDate!) * 90000) - first + 90000
        }
        shifts[discontinuity] = s
        return s
    }

    /// Decodes the queued pictures whose decode time has come; they arrive through onFrame.
    func decodeVideo(until seconds: Double) {
        while let p = pendingVideo.first, Double(p.dts ?? p.pts ?? 0) / 90000 <= seconds { pendingVideo.removeFirst(); video(p) }
    }

    // MARK: Video

    private func video(_ p: TSDemuxer.PES) {
        guard let pts = p.pts else { return }
        var nals: [Data] = []
        for n in TSDemuxer.nalUnits(p.data) {
            guard let type = n.first.map({ $0 & 0x1F }) else { continue }
            switch type {
            case 7: if n != sps { sps = n; session = nil }
            case 8: if n != pps { pps = n; session = nil }
            case 9: break   // access unit delimiter
            default: nals.append(n)
            }
        }
        guard !nals.isEmpty, makeSessionIfNeeded(), let session, let videoFormat else { return }
        var avcc = Data()
        for n in nals { var len = UInt32(n.count).bigEndian; avcc.append(Data(bytes: &len, count: 4)); avcc.append(n) }
        var block: CMBlockBuffer?
        let bytes = avcc.count
        guard CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: bytes, blockAllocator: kCFAllocatorDefault,
                                                 customBlockSource: nil, offsetToData: 0, dataLength: bytes, flags: 0, blockBufferOut: &block) == noErr,
              let block else { return }
        avcc.withUnsafeBytes { _ = CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: bytes) }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMTime(value: pts, timescale: 90000),
                                        decodeTimeStamp: CMTime(value: p.dts ?? pts, timescale: 90000))
        var size = bytes
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: videoFormat, sampleCount: 1,
                                        sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 1, sampleSizeArray: &size,
                                        sampleBufferOut: &sample) == noErr, let sample else { return }
        VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample, flags: [._EnableAsynchronousDecompression], infoFlagsOut: nil) { [weak self] status, _, image, pts, _ in
            guard status == noErr, let image else { return }
            self?.onFrame?(Frame(pts: pts.seconds, pixels: image))
        }
    }

    private func makeSessionIfNeeded() -> Bool {
        if session != nil { return true }
        guard let sps, let pps else { return false }
        var fmt: CMFormatDescription?
        let ok = sps.withUnsafeBytes { s in pps.withUnsafeBytes { p -> OSStatus in
            let ptrs = [s.bindMemory(to: UInt8.self).baseAddress!, p.bindMemory(to: UInt8.self).baseAddress!]
            let sizes = [sps.count, pps.count]
            return CMVideoFormatDescriptionCreateFromH264ParameterSets(allocator: kCFAllocatorDefault, parameterSetCount: 2, parameterSetPointers: ptrs,
                                                                       parameterSetSizes: sizes, nalUnitHeaderLength: 4, formatDescriptionOut: &fmt)
        } }
        guard ok == noErr, let fmt else { failure = "H.264 parameter sets unreadable"; return false }
        videoFormat = fmt
        let attrs: [String: Any] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                                    kCVPixelBufferMetalCompatibilityKey as String: true,
                                    kCVPixelBufferIOSurfacePropertiesKey as String: [:]]
        var s: VTDecompressionSession?
        guard VTDecompressionSessionCreate(allocator: kCFAllocatorDefault, formatDescription: fmt, decoderSpecification: nil,
                                           imageBufferAttributes: attrs as CFDictionary, outputCallback: nil, decompressionSessionOut: &s) == noErr
        else { failure = "No H.264 decoder"; return false }
        session = s
        return true
    }

    // MARK: Audio

    private func audio(_ p: TSDemuxer.PES) {
        if let pts = p.pts { decodeADTS(p.data, at: Double(pts) / 90000) }
    }

    /// AAC-LC frames in ADTS, the first starting at `start` seconds; also used for AAC radio.
    func decodeADTS(_ data: Data, at start: Double) {
        for (k, f) in TSDemuxer.adtsFrames(data).enumerated() {
            guard f.profile == 2 else { failure = "AAC profile \(f.profile) not supported"; continue }   // AAC-LC
            if aacFormat?.sampleRate != f.sampleRate || aacFormat?.channelCount != AVAudioChannelCount(f.channels) {
                var asbd = AudioStreamBasicDescription(mSampleRate: f.sampleRate, mFormatID: kAudioFormatMPEG4AAC, mFormatFlags: 0,
                                                       mBytesPerPacket: 0, mFramesPerPacket: 1024, mBytesPerFrame: 0,
                                                       mChannelsPerFrame: UInt32(f.channels), mBitsPerChannel: 0, mReserved: 0)
                guard let inFmt = AVAudioFormat(streamDescription: &asbd) else { failure = "AAC format"; return }
                aacFormat = inFmt
                audioConverter = AVAudioConverter(from: inFmt, to: Self.outFormat)
            }
            guard let aacFormat, let audioConverter else { return }
            let packet = AVAudioCompressedBuffer(format: aacFormat, packetCapacity: 1, maximumPacketSize: f.payload.count)
            f.payload.withUnsafeBytes { packet.data.copyMemory(from: $0.baseAddress!, byteCount: f.payload.count) }
            packet.byteLength = UInt32(f.payload.count)
            packet.packetCount = 1
            packet.packetDescriptions?.pointee = AudioStreamPacketDescription(mStartOffset: 0, mVariableFramesInPacket: 0, mDataByteSize: UInt32(f.payload.count))
            let frames = AVAudioFrameCount(1024 * Self.outFormat.sampleRate / f.sampleRate + 64)
            guard let pcm = AVAudioPCMBuffer(pcmFormat: Self.outFormat, frameCapacity: frames) else { return }
            var given = false
            var error: NSError?
            audioConverter.convert(to: pcm, error: &error) { _, status in
                if given { status.pointee = .noDataNow; return nil }
                given = true; status.pointee = .haveData; return packet
            }
            guard error == nil, pcm.frameLength > 0 else { continue }
            onSound?(Sound(pts: start + Double(k) * 1024 / f.sampleRate, pcm: pcm))
        }
    }
}
