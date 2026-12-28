import AppKit
import XCTest
@testable import RetroMac

final class CursorSetTests: XCTestCase {
    /// Every bundled set: each role names a picture of its size in points, at one pixel a point or
    /// finer, one frame below the other, with its hotspot inside (Lastenheft 58a, C01).
    func testEverySetFitsItsManifest() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Resources/Cursors")
        for set in try FileManager.default.contentsOfDirectory(atPath: root.path) where !set.hasPrefix(".") {
            let dir = root.appendingPathComponent(set)
            let manifest = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: dir.appendingPathComponent("manifest.json"))) as? [String: [String: Any]], set)
            for (role, meta) in manifest {
                XCTAssertNotNil(CursorSlot(rawValue: role), "\(set)/\(role)")
                let size = try XCTUnwrap(meta["size"] as? [Double]), hot = try XCTUnwrap(meta["hotspot"] as? [Double])
                let frames = try XCTUnwrap(meta["frameCount"] as? Int)
                let rep = try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: dir.appendingPathComponent("\(role).png"))), "\(set)/\(role)")
                // XP's set is drawn finer than two pixels a point and shown smaller.
                let scale = Double(rep.pixelsWide) / size[0]
                XCTAssertTrue(scale >= 1, "\(set)/\(role) is \(rep.pixelsWide) pixels for \(size[0]) points")
                XCTAssertEqual(Double(rep.pixelsHigh), size[1] * scale * Double(frames), accuracy: 2 * Double(frames), "\(set)/\(role)")
                XCTAssertTrue(hot[0] >= 0 && hot[0] < size[0] && hot[1] >= 0 && hot[1] < size[1], "\(set)/\(role) hotspot")
            }
        }
    }

    /// Windows' arrow is white with a black edge, IRIX's is red: the pixel inside the arrow's body.
    func testTheArrowsColours() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Resources/Cursors")
        for (set, red, green) in [("Retrosmart", 1.0, 1.0), ("Windows95", 1, 1), ("OS2Warp", 1, 1), ("IRIX", 1, 0)] {
            let rep = try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: root.appendingPathComponent("\(set)/arrow.png"))), set)
            let c = try XCTUnwrap(rep.colorAt(x: 6, y: 14), set)
            XCTAssertEqual(Double(c.redComponent), red, accuracy: 0.05, set)
            XCTAssertEqual(Double(c.greenComponent), green, accuracy: 0.2, set)
        }
    }
}
