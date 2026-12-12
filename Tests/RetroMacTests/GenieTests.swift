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
            let start = Genie.strips(window: window, tile: tile, edge: edge, progress: 0)
            XCTAssertEqual(start.count, Genie.strips)
            let union = start.dropFirst().reduce(start[0].bounds) { $0.union($1.bounds) }
            XCTAssertEqual(union.minX, window.minX, accuracy: 0.01, edge); XCTAssertEqual(union.maxX, window.maxX, accuracy: 0.01, edge)
            XCTAssertEqual(union.minY, window.minY, accuracy: 0.01, edge); XCTAssertEqual(union.maxY, window.maxY, accuracy: 0.01, edge)
            for q in Genie.strips(window: window, tile: tile, edge: edge, progress: 1) {
                XCTAssertTrue(tile.insetBy(dx: -0.01, dy: -0.01).contains(q.bounds), "\(edge): \(q.bounds) outside \(tile)")
            }
            // Midway, each strip's far edge is the next one's near edge: no steps between them.
            let mid = Genie.strips(window: window, tile: tile, edge: edge, progress: 0.3)
            for (far, near) in zip(mid, mid.dropFirst()) {
                let shared = edge == "bottom" ? [(far.bottomLeft, near.topLeft), (far.bottomRight, near.topRight)]
                    : edge == "left" ? [(far.bottomLeft, near.bottomRight), (far.topLeft, near.topRight)]
                    : [(far.bottomRight, near.bottomLeft), (far.topRight, near.topLeft)]
                for (a, b) in shared { XCTAssertEqual(a.x, b.x, accuracy: 0.001, edge); XCTAssertEqual(a.y, b.y, accuracy: 0.001, edge) }
            }
        }
    }

    /// The transform puts the layer's corners on the trapezoid's.
    func testTransformLaysTheStripOnItsTrapezoid() {
        let q = Genie.Quad(bottomLeft: CGPoint(x: 40, y: 10), bottomRight: CGPoint(x: 70, y: 10),
                           topRight: CGPoint(x: 120, y: 50), topLeft: CGPoint(x: 0, y: 50))
        let size = CGSize(width: 600, height: 8), m = Genie.transform(size, onto: q)
        func map(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            let w = x * m.m14 + y * m.m24 + m.m44
            return CGPoint(x: (x * m.m11 + y * m.m21 + m.m41) / w, y: (x * m.m12 + y * m.m22 + m.m42) / w)
        }
        for (p, want) in [(map(0, 0), q.bottomLeft), (map(600, 0), q.bottomRight), (map(600, 8), q.topRight), (map(0, 8), q.topLeft)] {
            XCTAssertEqual(p.x, want.x, accuracy: 0.001); XCTAssertEqual(p.y, want.y, accuracy: 0.001)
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
}
