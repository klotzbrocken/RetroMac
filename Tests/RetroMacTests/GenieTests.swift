import AppKit
import XCTest
@testable import RetroMac

final class GenieTests: XCTestCase {

    private let window = CGRect(x: 300, y: 400, width: 600, height: 400)

    /// At the start the strips cover the window exactly; at the end they lie in the tile.
    func testStripsStartAsTheWindowAndEndInTheTile() {
        for (edge, tile) in [("bottom", CGRect(x: 100, y: 10, width: 48, height: 48)),
                             ("left", CGRect(x: 10, y: 100, width: 48, height: 48)),
                             ("right", CGRect(x: 1400, y: 100, width: 48, height: 48))] {
            let start = Genie.strips(window: window, tile: tile, edge: edge, progress: 0, count: 64)
            XCTAssertEqual(start.count, 64)
            let union = start.dropFirst().reduce(start[0].bounds) { $0.union($1.bounds) }
            XCTAssertEqual(union.minX, window.minX, accuracy: 0.01, edge); XCTAssertEqual(union.maxX, window.maxX, accuracy: 0.01, edge)
            XCTAssertEqual(union.minY, window.minY, accuracy: 0.01, edge); XCTAssertEqual(union.maxY, window.maxY, accuracy: 0.01, edge)
            for q in Genie.strips(window: window, tile: tile, edge: edge, progress: 1, count: 64) {
                XCTAssertTrue(tile.insetBy(dx: -0.01, dy: -0.01).contains(q.bounds), "\(edge): \(q.bounds) outside \(tile)")
            }
            // Midway, each strip's far edge is the next one's near edge: no steps between them.
            let mid = Genie.strips(window: window, tile: tile, edge: edge, progress: 0.3, count: 64)
            for (far, near) in zip(mid, mid.dropFirst()) {
                let shared = edge == "bottom" ? [(far.bottomLeft, near.topLeft), (far.bottomRight, near.topRight)]
                    : edge == "left" ? [(far.bottomLeft, near.bottomRight), (far.topLeft, near.topRight)]
                    : [(far.bottomRight, near.bottomLeft), (far.topRight, near.topLeft)]
                for (a, b) in shared { XCTAssertEqual(a.x, b.x, accuracy: 0.001, edge); XCTAssertEqual(a.y, b.y, accuracy: 0.001, edge) }
            }
        }
    }

    /// The strips, as laid at the start, show the picture as it is: each takes its own part.
    func testStripsShowThePictureTheRightWayRound() throws {
        let size = 128
        let ctx = try XCTUnwrap(CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 64, width: 128, height: 64))   // top half red
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))    // bottom left blue
        ctx.setFillColor(CGColor(red: 0, green: 1, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 64, y: 0, width: 64, height: 64))   // bottom right green
        let image = try XCTUnwrap(ctx.makeImage())
        let frame = CGRect(x: 0, y: 0, width: size, height: size)
        for edge in ["bottom", "left", "right"] {
            let host = CALayer(); host.frame = frame
            Genie.layers(image, window: frame, tile: CGRect(x: 40, y: 0, width: 8, height: 8), edge: edge, reverse: false).forEach(host.addSublayer)
            let out = try XCTUnwrap(CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            host.render(in: out)
            let px = try XCTUnwrap(out.data).assumingMemoryBound(to: UInt8.self)
            // Memory row 0 is the top of the picture.
            func at(_ x: Int, _ yFromTop: Int) -> (UInt8, UInt8, UInt8) { let o = (yFromTop * size + x) * 4; return (px[o], px[o + 1], px[o + 2]) }
            let top = at(20, 13), left = at(20, 101), right = at(101, 101)
            XCTAssertTrue(top.0 > 200 && top.1 < 60 && top.2 < 60, "\(edge): top is not red")
            XCTAssertTrue(left.2 > 200 && left.0 < 60 && left.1 < 60, "\(edge): bottom left is not blue")
            XCTAssertTrue(right.1 > 200 && right.0 < 60 && right.2 < 60, "\(edge): bottom right is not green")
        }
    }

    /// G03: the audit's case (window 150,140 1150×740 into a 56 pt tile at 1200,0). The far end
    /// moves well before two thirds of the time, nothing shows beyond the tile, and what went
    /// in stays in.
    func testThePictureNeverPassesTheTile() {
        let window = CGRect(x: 150, y: 140, width: 1150, height: 740), tile = CGRect(x: 1200, y: 0, width: 56, height: 56)
        let early = Genie.strips(window: window, tile: tile, edge: "bottom", progress: 0.4, count: 370)
        XCTAssertLessThan(early[0].topLeft.y, window.maxY - 20, "the far end has started down by 200 ms")
        var lastIn = 0
        for p in stride(from: CGFloat(0), through: 1, by: 0.02) {
            let quads = Genie.strips(window: window, tile: tile, edge: "bottom", progress: p, count: 370)
            for q in quads { XCTAssertGreaterThanOrEqual(q.bounds.minY, tile.minY - 0.01, "below the tile at \(p)") }
            let inside = quads.filter { $0.bounds.maxY <= tile.maxY + 0.01 }.count
            XCTAssertGreaterThanOrEqual(inside, lastIn, "a strip came back out at \(p)")
            lastIn = inside
        }
    }

    /// G58-02: the far end follows Snow Leopard's filmed far edge (Lastenheft 58, scene C) within
    /// ten points at 300, 367 and 400 ms, and slows down before it reaches the tile.
    func testTheFarEndSlowsIntoTheTile() {
        let window = CGRect(x: 150, y: 140, width: 1150, height: 740), tile = CGRect(x: 1200, y: 0, width: 56, height: 56)
        func share(_ ms: Double) -> CGFloat {
            let top = Genie.strips(window: window, tile: tile, edge: "bottom", progress: CGFloat(ms / 500), count: 64)[0].topLeft.y
            return (window.maxY - top) / (window.maxY - tile.maxY)
        }
        for (ms, film) in [(300.0, 0.458), (367.0, 0.710), (400.0, 0.818)] {
            XCTAssertEqual(share(ms), film, accuracy: 0.10, "\(ms) ms")
        }
        let steps = stride(from: 300.0, through: 500, by: 33.4).map(share)
        let widths = zip(steps.dropFirst(), steps).map { $0 - $1 }
        XCTAssertGreaterThan(widths.first!, widths.last!, "the far end does not slow down before the tile")
    }

    /// G58-03: the way back hands over once macOS draws the window at its own frame.
    func testTheWayBackEndsWhenTheWindowStandsAtItsFrame() {
        let frame = CGRect(x: 300, y: 200, width: 700, height: 500)
        XCTAssertTrue(MinimizeZoom.landed(CGRect(x: 300.5, y: 200, width: 700, height: 499.5), at: frame))
        XCTAssertFalse(MinimizeZoom.landed(CGRect(x: 323, y: 221, width: 686, height: 490), at: frame), "still growing")
    }
}
