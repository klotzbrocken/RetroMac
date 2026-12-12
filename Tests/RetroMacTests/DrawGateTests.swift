import CoreVideo
import XCTest
import ScreenCaptureKit
@testable import RetroMac

/// The shader is drawn for a new picture, not for every tick of the display.
final class DrawGateTests: XCTestCase {
    /// Runs `gate` at 60 ticks a second and counts the draws.
    private func draws(_ gate: inout DrawGate, from: Double, seconds: Double, continuous: Bool = false, settle: Double = 0) -> Int {
        (0..<Int(seconds * 60)).reduce(0) { n, i in
            let now = from + Double(i) / 60
            guard gate.isDue(at: now, revision: 1, continuous: continuous, settle: settle) else { return n }
            gate.drew(at: now)
            return n + 1
        }
    }

    func testAStillPictureIsDrawnOnceASecond() {
        var gate = DrawGate()
        _ = draws(&gate, from: 100, seconds: 1)
        XCTAssertLessThanOrEqual(draws(&gate, from: 101, seconds: 10), 11)
        gate.received(changed: false, at: 111)   // the echo of our own draw
        XCTAssertLessThanOrEqual(draws(&gate, from: 111, seconds: 1), 1)
        gate.received(changed: true, at: 112)
        XCTAssertTrue(gate.isDue(at: 112, revision: 1, continuous: false, settle: 0))
    }

    func testWhatMovesKeepsRunning() {
        var gate = DrawGate()
        XCTAssertEqual(draws(&gate, from: 100, seconds: 2, continuous: true), 120, "a shader with grain or flicker")
        gate.received(changed: true, at: 102)
        XCTAssertGreaterThanOrEqual(draws(&gate, from: 102, seconds: 1.5, settle: 1.5), 89, "an afterglow fading")
        XCTAssertLessThanOrEqual(draws(&gate, from: 104, seconds: 2, settle: 1.5), 2, "and gone")
    }

    func testSettingsAndHeldPicturesAreShown() {
        var gate = DrawGate()
        _ = draws(&gate, from: 100, seconds: 2)
        gate.drew(at: 102)
        XCTAssertFalse(gate.isDue(at: 102.1, revision: 1, continuous: false, settle: 0))
        XCTAssertTrue(gate.isDue(at: 102.1, revision: 2, continuous: false, settle: 0), "a slider moved")
        gate.drew(at: 102.1); gate.drew(at: 102.1)
        // Pictures left out while the wallpaper is swapped: the first one after counts, repeat or not.
        gate.skippedPicture()
        XCTAssertTrue(gate.isDue(at: 102.2, revision: 2, continuous: false, settle: 0))
        gate.received(changed: false, at: 102.3)
        XCTAssertTrue(gate.isDue(at: 102.3, revision: 2, continuous: false, settle: 0))
    }

    func testARepeatedFrameIsNotNew() throws {
        func frame(_ width: Int, _ height: Int, touch: (Int, Int)? = nil) throws -> CVPixelBuffer {
            var b: CVPixelBuffer?
            CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &b)
            let buffer = try XCTUnwrap(b)
            CVPixelBufferLockBaseAddress(buffer, [])
            defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
            let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer)), row = CVPixelBufferGetBytesPerRow(buffer)
            memset(base, 7, row * height)
            if row > width * 4 { memset(base + width * 4, Int32.random(in: 0...255), row - width * 4) }   // padding is no picture
            if let (x, y) = touch { (base + y * row + x * 4).storeBytes(of: 99, as: UInt8.self) }
            return buffer
        }
        var c = FrameComparer()
        XCTAssertTrue(c.isNew(try frame(101, 60)))
        XCTAssertFalse(c.isNew(try frame(101, 60)))
        XCTAssertTrue(c.isNew(try frame(101, 60, touch: (100, 59))), "its last pixel")
        XCTAssertTrue(c.isNew(try frame(101, 60)), "and back")
        XCTAssertFalse(c.isNew(try frame(101, 60)))
        XCTAssertTrue(c.isNew(try frame(100, 60)), "another size")
    }

    func testStillAndMovingPresets() throws {
        let moves = { PresetRegistry.moves(try PresetRegistry.source(named: $0)) }
        for id in ["zfast-crt", "crt-readable", "lcd-tft", "crt-lottes", "lcd-lite", "water-damage", "lcd-pixel-errors", "lcd-image-retention"] { XCTAssertFalse(try moves(id), id) }
        for id in ["vhs", "crt-lite", "bw-film", "amber-monitor", "crt-damage"] { XCTAssertTrue(try moves(id), id) }
        XCTAssertTrue(PresetRegistry.moves("struct U { uint tick; };"), "a custom shader with names of its own")
    }

    func testOnlyTheSystemsOwnStopsAreRetried() {
        let error = { NSError(domain: SCStreamErrorDomain, code: $0) }
        XCTAssertFalse(ScreenCaptureManager.mayRestart(after: error(SCStreamError.Code.userDeclined.rawValue)))
        XCTAssertFalse(ScreenCaptureManager.mayRestart(after: error(SCStreamError.Code.userStopped.rawValue)))
        XCTAssertTrue(ScreenCaptureManager.mayRestart(after: error(SCStreamError.Code.internalError.rawValue)))
        XCTAssertTrue(ScreenCaptureManager.mayRestart(after: ScreenCaptureManager.CaptureError.noDisplay))
        XCTAssertEqual(OverlayWindowController.retryDelays.count, 4)
    }
}
