import XCTest
import AVFoundation
import CommonCrypto
@testable import RetroMac

/// RetroMac TV's own decoding path (Lastenheft 67, 5): the transport stream's parts and, with a
/// real segment in RETROMAC_TS_SAMPLE, pictures and sound out of it.
final class TVCastTests: XCTestCase {
    func testNALUnitsAndADTSFramesAreFound() {
        let annexB = Data([0, 0, 0, 1, 0x67, 1, 2, 0, 0, 1, 0x68, 3, 0, 0, 0, 1, 0x65, 9, 9])
        XCTAssertEqual(TSDemuxer.nalUnits(annexB), [Data([0x67, 1, 2]), Data([0x68, 3]), Data([0x65, 9, 9])])
        // Two ADTS frames, AAC-LC, 48 kHz (index 3), stereo, nine bytes each with no CRC.
        let adts: [UInt8] = [0xFF, 0xF1, 0x4C, 0x80, 0x01, 0x3F, 0xFC, 0xAA, 0xBB]
        let frames = TSDemuxer.adtsFrames(Data(adts + adts))
        XCTAssertEqual(frames.count, 2)
        XCTAssertEqual(frames.first?.sampleRate, 48000)
        XCTAssertEqual(frames.first?.channels, 2)
        XCTAssertEqual(frames.first?.profile, 2)
        XCTAssertEqual(frames.first?.payload, Data([0xAA, 0xBB]))
    }

    func testARealSegmentDecodes() throws {
        guard let path = ProcessInfo.processInfo.environment["RETROMAC_TS_SAMPLE"] else { throw XCTSkip("no sample segment") }
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        var d = TSDemuxer()
        let pes = d.feed(data) + d.flush()
        XCTAssertEqual(Set(d.streams.values), [0x1B, 0x0F])
        XCTAssertGreaterThan(pes.count, 100)

        let decoder = TVCastDecoder()
        var frames: [TVCastDecoder.Frame] = [], sounds: [TVCastDecoder.Sound] = []
        let lock = NSLock()
        decoder.onFrame = { f in lock.lock(); frames.append(f); lock.unlock() }
        decoder.onSound = { s in lock.lock(); sounds.append(s); lock.unlock() }
        decoder.feed(segment: data)
        XCTAssertEqual(decoder.videoEnd! - decoder.videoStart!, 5.96, accuracy: 0.1)
        decoder.decodeVideo(until: .infinity)
        let until = Date().addingTimeInterval(5)
        while Date() < until { RunLoop.current.run(until: Date().addingTimeInterval(0.1)); lock.lock(); let n = frames.count; lock.unlock(); if n > 100 { break } }
        lock.lock(); defer { lock.unlock() }
        XCTAssertNil(decoder.failure)
        XCTAssertGreaterThan(frames.count, 100, "pictures")
        XCTAssertGreaterThan(sounds.count, 100, "sound")
        let samples = sounds.reduce(0) { $0 + Int($1.pcm.frameLength) }
        let span = (sounds.last!.pts - sounds.first!.pts)
        print("TVCast sample: \(frames.count) frames \(CVPixelBufferGetWidth(frames[0].pixels))×\(CVPixelBufferGetHeight(frames[0].pixels)), \(samples) samples over \(span) s")
        XCTAssertEqual(Double(samples) / 48000, span, accuracy: 0.2)
        let peak = sounds.flatMap { s in (0..<Int(s.pcm.frameLength)).map { abs(s.pcm.floatChannelData![0][$0]) } }.max() ?? 0
        XCTAssertGreaterThan(peak, 0.01, "not silence")
    }
}

/// The playlist reading behind Pluto: separate sound, AES-128 with and without IV, discontinuities, DRM refused.
final class TVCastFetcherTests: XCTestCase {
    let base = URL(string: "https://example.test/live/master.m3u8")!

    func testVariantNearest720AndItsDefaultSound() {
        let master = """
        #EXTM3U
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="Described",URI="audio/ad.m3u8"
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="Original",DEFAULT=YES,URI="audio/en.m3u8"
        #EXT-X-STREAM-INF:BANDWIDTH=640000,AUDIO="a"
        low.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=3300000,AUDIO="a"
        hd.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=6000000,AUDIO="a"
        uhd.m3u8
        """
        let v = TVCastFetcher.variant(master, base: base)
        XCTAssertEqual(v?.video.lastPathComponent, "hd.m3u8")
        XCTAssertEqual(v?.audio?.absoluteString, "https://example.test/live/audio/en.m3u8")
        let sized = "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1,RESOLUTION=640x360\na.m3u8\n#EXT-X-STREAM-INF:BANDWIDTH=2,RESOLUTION=1280x720\nb.m3u8\n#EXT-X-STREAM-INF:BANDWIDTH=3,RESOLUTION=1920x1080\nc.m3u8"
        XCTAssertEqual(TVCastFetcher.variant(sized, base: base)?.video.lastPathComponent, "b.m3u8")
        XCTAssertNil(TVCastFetcher.variant(sized, base: base)?.audio)
    }

    func testSegmentsCarryKeyDiscontinuityAndDate() throws {
        let media = """
        #EXTM3U
        #EXT-X-TARGETDURATION:5
        #EXT-X-DISCONTINUITY-SEQUENCE:7
        #EXT-X-MEDIA-SEQUENCE:100
        #EXT-X-PROGRAM-DATE-TIME:2026-12-14T05:10:55.000Z
        #EXT-X-KEY:METHOD=AES-128,URI="https://keys.test/1.key"
        #EXTINF:5,
        a.ts
        #EXT-X-DISCONTINUITY
        #EXT-X-KEY:METHOD=AES-128,URI="k2.key",IV=0x000102030405060708090A0B0C0D0E0F
        #EXTINF:4.5,
        b.ts
        #EXT-X-KEY:METHOD=NONE
        #EXTINF:5,
        c.ts
        """
        let (segs, target) = try TVCastFetcher.segments(media, base: base)
        XCTAssertEqual(target, 5)
        XCTAssertEqual(segs.map(\.seq), [100, 101, 102])
        XCTAssertEqual(segs.map(\.discontinuity), [7, 8, 8])
        XCTAssertEqual(segs[0].key?.absoluteString, "https://keys.test/1.key")
        XCTAssertNil(segs[0].iv)
        XCTAssertEqual(segs[1].key?.absoluteString, "https://example.test/live/k2.key")
        XCTAssertEqual(segs[1].iv, Data(0..<16))
        XCTAssertNil(segs[2].key)
        XCTAssertEqual(segs[1].date!.timeIntervalSince(segs[0].date!), 5, accuracy: 0.001)
        XCTAssertEqual(TVCastFetcher.iv(258), Data(repeating: 0, count: 14) + Data([1, 2]))

        XCTAssertThrowsError(try TVCastFetcher.segments("#EXTM3U\n#EXT-X-KEY:METHOD=SAMPLE-AES,URI=\"skd://x\"\n#EXTINF:5,\na.ts", base: base))
        XCTAssertThrowsError(try TVCastFetcher.segments("#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI=\"k\",KEYFORMAT=\"com.apple.streamingkeydelivery\"\n#EXTINF:5,\na.ts", base: base))
        XCTAssertThrowsError(try TVCastFetcher.segments("#EXTM3U\n#EXT-X-MAP:URI=\"init.mp4\"\n#EXTINF:5,\na.m4s", base: base))
    }

    func testAESRoundTrip() {
        let key = Data(0..<16), iv = TVCastFetcher.iv(6156), plain = Data((0..<1000).map { UInt8($0 & 0xFF) })
        var enc = Data(count: plain.count + 16), moved = 0
        _ = enc.withUnsafeMutableBytes { o in plain.withUnsafeBytes { p in key.withUnsafeBytes { k in iv.withUnsafeBytes { v in
            CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding), k.baseAddress, 16, v.baseAddress, p.baseAddress, plain.count, o.baseAddress, o.count, &moved)
        } } } }
        XCTAssertEqual(TVCastFetcher.decrypt(enc.prefix(moved), key: key, iv: iv), plain)
    }
}

/// A live radio stream, only with RETROMAC_RADIO_URL set: sound arrives, gapless and not silent.
final class TVCastRadioTests: XCTestCase {
    func testALiveStreamDecodes() throws {
        guard let s = ProcessInfo.processInfo.environment["RETROMAC_RADIO_URL"], let url = URL(string: s) else { throw XCTSkip("no radio URL") }
        let radio = TVCastRadio(url: url)
        var sounds: [TVCastDecoder.Sound] = [], errors: [String] = []
        let lock = NSLock()
        radio.onSound = { x in lock.lock(); sounds.append(x); lock.unlock() }
        radio.onError = { e in lock.lock(); errors.append(e); lock.unlock() }
        radio.start()
        let until = Date().addingTimeInterval(6)
        while Date() < until { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
        radio.stop()
        lock.lock(); defer { lock.unlock() }
        XCTAssertEqual(errors, [])
        let frames = sounds.reduce(0) { $0 + Int($1.pcm.frameLength) }
        print("TVCast radio: \(sounds.count) chunks, \(Double(frames) / 48000) s")
        XCTAssertGreaterThan(frames, 48000 * 2)
        if let last = sounds.last { XCTAssertEqual(last.pts + Double(last.pcm.frameLength) / 48000, Double(frames) / 48000, accuracy: 0.001) }
        let peak = sounds.flatMap { s in (0..<Int(s.pcm.frameLength)).map { abs(s.pcm.floatChannelData![0][$0]) } }.max() ?? 0
        XCTAssertGreaterThan(peak, 0.01)
    }
}
