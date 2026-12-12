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
            let union = start.dropFirst().reduce(start[0]) { $0.union($1) }
            XCTAssertEqual(union.minX, window.minX, accuracy: 0.01, edge); XCTAssertEqual(union.maxX, window.maxX, accuracy: 0.01, edge)
            XCTAssertEqual(union.minY, window.minY, accuracy: 0.01, edge); XCTAssertEqual(union.maxY, window.maxY, accuracy: 0.01, edge)
            for r in Genie.strips(window: window, tile: tile, edge: edge, progress: 1) {
                XCTAssertTrue(tile.insetBy(dx: -0.01, dy: -0.01).contains(r), "\(edge): \(r) outside \(tile)")
            }
        }
    }

    /// The strips, as laid at the start, show the picture as it is: each takes its own part.
    func testStripsShowThePictureTheRightWayRound() throws {
        let size = 96
        let ctx = try XCTUnwrap(CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 48, width: 96, height: 48))   // top half red
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 48, height: 48))    // bottom left blue
        ctx.setFillColor(CGColor(red: 0, green: 1, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 48, y: 0, width: 48, height: 48))   // bottom right green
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
            let top = at(20, 10), left = at(20, 80), right = at(80, 80)
            XCTAssertTrue(top.0 > 200 && top.1 < 60 && top.2 < 60, "\(edge): top is not red")
            XCTAssertTrue(left.2 > 200 && left.0 < 60 && left.1 < 60, "\(edge): bottom left is not blue")
            XCTAssertTrue(right.1 > 200 && right.0 < 60 && right.2 < 60, "\(edge): bottom right is not green")
        }
    }
}
