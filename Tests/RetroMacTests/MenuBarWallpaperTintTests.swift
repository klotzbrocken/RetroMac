import XCTest
@testable import RetroMac

final class MenuBarWallpaperTintTests: XCTestCase {
    private func pixels(_ image: CGImage) -> [UInt8] {
        let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Array(UnsafeBufferPointer(start: ctx.data!.bindMemory(to: UInt8.self, capacity: image.width * image.height * 4),
                                         count: image.width * image.height * 4))
    }

    /// The band under the bar, not the strip painted into the top: blue at the left, green at the right.
    func testStripIsTheBandUnderTheBar() throws {
        let ctx = CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 800,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(red: 0, green: 0, blue: 1, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        ctx.setFillColor(red: 0, green: 1, blue: 0, alpha: 1); ctx.fill(CGRect(x: 100, y: 0, width: 100, height: 100))
        ctx.setFillColor(red: 1, green: 0, blue: 0, alpha: 1); ctx.fill(CGRect(x: 0, y: 90, width: 200, height: 10))   // the top 10 rows
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("tint-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: url) }
        try XCTUnwrap(NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])).write(to: url)

        let strip = try XCTUnwrap(MenuBarWallpaperTint.strip(of: url, screen: CGSize(width: 200, height: 100), bar: 10))
        let p = pixels(strip)
        XCTAssertEqual(strip.width, 48)
        XCTAssertEqual(Array(p[8..<11]), [0, 0, 255])          // column 2
        XCTAssertEqual(Array(p[45 * 4..<45 * 4 + 3]), [0, 255, 0])
    }

    /// The "color" blend at alpha k is grey + k · (colour − its luma), as measured on the shots.
    func testColorBlendAddsHueKeepingBrightness() {
        let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(red: 176 / 255, green: 176 / 255, blue: 176 / 255, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        ctx.setBlendMode(.color); ctx.setAlpha(0.46)
        ctx.setFillColor(red: 128 / 255, green: 44 / 255, blue: 108 / 255, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        let p = ctx.data!.bindMemory(to: UInt8.self, capacity: 4)
        // Snow Leopard's bottom row over Aurora: 199, 163, 193 in the shot.
        XCTAssertEqual(Double(p[0]), 199, accuracy: 4); XCTAssertEqual(Double(p[1]), 163, accuracy: 4); XCTAssertEqual(Double(p[2]), 193, accuracy: 4)
    }

    /// The cover of a second display's bar is the picture's own top, cropped as macOS fills the screen.
    func testCoverIsThePicturesTop() throws {
        let ctx = CGContext(data: nil, width: 400, height: 100, bitsPerComponent: 8, bytesPerRow: 1600,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(red: 0, green: 0, blue: 1, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 100))
        ctx.setFillColor(red: 1, green: 0, blue: 0, alpha: 1); ctx.fill(CGRect(x: 0, y: 90, width: 400, height: 10))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("cover-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: url) }
        try XCTUnwrap(NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])).write(to: url)

        // A 400 × 100 picture on a 200 × 100 screen: the middle half, its top 10 rows.
        let band = try XCTUnwrap(SecondaryMenuBarCover.topBand(of: url, screen: CGSize(width: 200, height: 100), height: 10))
        XCTAssertEqual(band.width, 200); XCTAssertEqual(band.height, 10)
        let p = pixels(band)
        XCTAssertTrue(stride(from: 0, to: p.count, by: 4).allSatisfy { p[$0] == 255 && p[$0 + 2] == 0 }, "all red")
    }
}
