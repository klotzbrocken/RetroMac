import CoreVideo
import Foundation

/// Decides whether a view has something new to draw. A shader that stands still over a picture
/// that stands still was redrawn 30 to 120 times a second for nothing.
struct DrawGate {
    /// A still picture is drawn again this often all the same: a present the window server dropped
    /// (a window not on screen yet) then shows a second late rather than never.
    static let heartbeat = 1.0

    /// Two draws per change: a picture that arrives while the one before it is being drawn still gets its own.
    private var pending = 0
    private var lastChange = -Double.infinity
    private var lastDraw = -Double.infinity
    private var revision = -1
    private var skipped = false

    /// A captured picture arrived; `changed` is false for a repeat of the one before.
    mutating func received(changed: Bool, at now: Double) {
        guard changed || skipped else { return }
        skipped = false
        pending = 2
        lastChange = now
    }

    /// A captured picture was left out: the next one counts as new even when it repeats this one.
    mutating func skippedPicture() { skipped = true }

    /// `revision` counts the renderer's own changes (preset, strength, bloom), `continuous` is for
    /// shaders that move by themselves, `settle` how long an afterglow keeps fading after a change.
    mutating func isDue(at now: Double, revision: Int, continuous: Bool, settle: Double) -> Bool {
        if revision != self.revision {
            self.revision = revision
            received(changed: true, at: now)
        }
        return continuous || skipped || pending > 0 || now - lastChange < settle || now - lastDraw >= Self.heartbeat
    }

    mutating func drew(at now: Double) {
        pending = max(0, pending - 1)
        lastDraw = now
    }
}

/// Tells a new picture from a repeat. ScreenCaptureKit sends a full frame whenever a window is
/// redrawn that its filter leaves out, the overlay itself included (measured on macOS 27): without
/// this, each draw would bring the next frame and the overlay would keep itself running.
struct FrameComparer {
    private var last: CVPixelBuffer?
    private var lastDifference = 0   // where things move, the next difference is near: found at once

    mutating func isNew(_ buffer: CVPixelBuffer) -> Bool {
        defer { last = buffer }
        guard let last, CVPixelBufferGetWidth(last) == CVPixelBufferGetWidth(buffer),
              CVPixelBufferGetHeight(last) == CVPixelBufferGetHeight(buffer) else { return true }
        CVPixelBufferLockBaseAddress(last, .readOnly)
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer {
            CVPixelBufferUnlockBaseAddress(last, .readOnly)
            CVPixelBufferUnlockBaseAddress(buffer, .readOnly)
        }
        guard let a = CVPixelBufferGetBaseAddress(last), let b = CVPixelBufferGetBaseAddress(buffer) else { return true }
        let rowA = CVPixelBufferGetBytesPerRow(last), rowB = CVPixelBufferGetBytesPerRow(buffer)
        let width = CVPixelBufferGetWidth(buffer) * 4, height = CVPixelBufferGetHeight(buffer)
        // shortcut: every second row on a Retina-sized picture, where a line is two pixels high. A
        // one-pixel change between two rows waits for the heartbeat; compare on the GPU if that shows.
        let step = width / 4 * height > 4_000_000 ? 2 : 1
        for i in stride(from: 0, to: height, by: step) {
            let y = (lastDifference + i) % height
            if memcmp(a + y * rowA, b + y * rowB, width) != 0 {
                lastDifference = y
                return true
            }
        }
        return false
    }
}
