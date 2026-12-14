import XCTest
import AVFoundation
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
