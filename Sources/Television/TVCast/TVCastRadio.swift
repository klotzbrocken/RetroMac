import AudioToolbox
import AVFoundation

/// A direct internet radio stream (MP3 or AAC over HTTP, as Icecast and Shoutcast send it),
/// decoded to the same 48 kHz stereo PCM as TV sound, with timestamps counted from the start
/// (Lastenheft 67, 5 and 8). MP3 goes through AudioFileStream; AAC is cut into ADTS frames
/// here and decoded like TV sound, since AudioFileStream gave up on a clean ADTS stream after
/// its first block ('wht?' on macOS 27).
final class TVCastRadio: NSObject, URLSessionDataDelegate {
    var onSound: ((TVCastDecoder.Sound) -> Void)?
    var onError: ((String) -> Void)?
    private var session: URLSession!
    private let url: URL
    private var stream: AudioFileStreamID?
    private var inFormat: AVAudioFormat?
    private var converter: AVAudioConverter?
    private var framesOut: Int64 = 0
    private var stopped = false
    private var aac: TVCastDecoder?
    private var adts = Data()
    private var aacSeconds = 0.0

    init(url: URL) {
        self.url = url
        super.init()
        session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
    }

    func start() { session.dataTask(with: url).resume() }
    func stop() { stopped = true; session.invalidateAndCancel() }
    deinit { if let stream { AudioFileStreamClose(stream) } }

    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let type = (response.mimeType ?? "").lowercased()
        guard (response as? HTTPURLResponse)?.statusCode ?? 200 < 400, type.hasPrefix("audio/") || type.isEmpty else {
            onError?("not a radio stream (\(type))"); return completionHandler(.cancel)
        }
        if type.contains("aac") {
            let d = TVCastDecoder()
            d.onSound = { [weak self] in self?.onSound?($0) }
            aac = d
            return completionHandler(.allow)
        }
        let hint = kAudioFileMP3Type
        let me = Unmanaged.passUnretained(self).toOpaque()
        AudioFileStreamOpen(me, { client, stream, property, _ in
            guard property == kAudioFileStreamProperty_ReadyToProducePackets else { return }
            Unmanaged<TVCastRadio>.fromOpaque(client).takeUnretainedValue().ready(stream)
        }, { client, bytes, packets, data, descriptions in
            Unmanaged<TVCastRadio>.fromOpaque(client).takeUnretainedValue().packets(bytes, packets, data, descriptions)
        }, hint, &stream)
        completionHandler(.allow)
    }

    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard !stopped else { return }
        if let aac { return adtsBytes(data, aac) }
        guard let stream else { return }
        data.withUnsafeBytes { _ = AudioFileStreamParseBytes(stream, UInt32(data.count), $0.baseAddress, []) }
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if !stopped { onError?(error?.localizedDescription ?? "stream ended") }
    }

    /// Whole ADTS frames go to the decoder; a frame cut by the network waits for its rest.
    private func adtsBytes(_ data: Data, _ decoder: TVCastDecoder) {
        adts.append(data)
        let b = [UInt8](adts)
        var i = 0, end = 0, frames = 0, rate = 0.0
        while i + 7 <= b.count {
            guard b[i] == 0xFF, b[i + 1] & 0xF6 == 0xF0 else { i += 1; end = i; continue }   // resync after a broken byte
            let len = Int(b[i + 3] & 3) << 11 | Int(b[i + 4]) << 3 | Int(b[i + 5] >> 5)
            guard len > 7 else { i += 1; end = i; continue }
            guard i + len <= b.count else { break }
            rate = [96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000, 7350][min(12, Int(b[i + 2] >> 2) & 0xF)]
            i += len; end = i; frames += 1
        }
        guard end > 0 else { return }
        if frames > 0 { decoder.decodeADTS(adts.prefix(end), at: aacSeconds); aacSeconds += Double(frames) * 1024 / rate }
        adts = Data(adts.dropFirst(end))
        if let f = decoder.failure { onError?(f) }
    }

    private func ready(_ stream: AudioFileStreamID) {
        var asbd = AudioStreamBasicDescription(), size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard AudioFileStreamGetProperty(stream, kAudioFileStreamProperty_DataFormat, &size, &asbd) == noErr,
              let f = AVAudioFormat(streamDescription: &asbd), let c = AVAudioConverter(from: f, to: TVCastDecoder.outFormat)
        else { onError?("unknown audio format"); return }
        var cookieSize: UInt32 = 0
        if AudioFileStreamGetPropertyInfo(stream, kAudioFileStreamProperty_MagicCookieData, &cookieSize, nil) == noErr, cookieSize > 0 {
            var cookie = Data(count: Int(cookieSize))
            if cookie.withUnsafeMutableBytes({ AudioFileStreamGetProperty(stream, kAudioFileStreamProperty_MagicCookieData, &cookieSize, $0.baseAddress!) }) == noErr {
                c.magicCookie = cookie
            }
        }
        inFormat = f
        converter = c
    }

    private func packets(_ bytes: UInt32, _ count: UInt32, _ data: UnsafeRawPointer, _ descriptions: UnsafeMutablePointer<AudioStreamPacketDescription>?) {
        guard let inFormat, let converter, count > 0 else { return }
        let descs = descriptions.map { Array(UnsafeBufferPointer(start: $0, count: Int(count))) }
            ?? (0..<Int(count)).map { AudioStreamPacketDescription(mStartOffset: Int64($0) * Int64(bytes / count), mVariableFramesInPacket: 0, mDataByteSize: bytes / count) }
        let packet = AVAudioCompressedBuffer(format: inFormat, packetCapacity: AVAudioPacketCount(count), maximumPacketSize: Int(descs.map(\.mDataByteSize).max() ?? 0))
        packet.data.copyMemory(from: data, byteCount: Int(bytes))
        packet.byteLength = bytes
        packet.packetCount = AVAudioPacketCount(count)
        for (i, d) in descs.enumerated() { packet.packetDescriptions?[i] = d }
        let perPacket = max(1, Double(inFormat.streamDescription.pointee.mFramesPerPacket))
        let capacity = AVAudioFrameCount(Double(count) * perPacket * TVCastDecoder.outFormat.sampleRate / inFormat.sampleRate + 4096)
        guard let pcm = AVAudioPCMBuffer(pcmFormat: TVCastDecoder.outFormat, frameCapacity: capacity) else { return }
        var given = false, error: NSError?
        converter.convert(to: pcm, error: &error) { _, status in
            if given { status.pointee = .noDataNow; return nil }
            given = true; status.pointee = .haveData; return packet
        }
        if let error { NSLog("[TVCast] radio convert: %@ status %d", error, converter.description); return }
        guard pcm.frameLength > 0 else { NSLog("[TVCast] radio: no frames from %d packets", count); return }
        onSound?(TVCastDecoder.Sound(pts: Double(framesOut) / TVCastDecoder.outFormat.sampleRate, pcm: pcm))
        framesOut += Int64(pcm.frameLength)
    }
}
