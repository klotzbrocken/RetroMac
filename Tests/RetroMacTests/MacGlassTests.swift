import XCTest
import Metal
@testable import RetroMac

/// Macintosh Glass (concept 79): the rim and the sheen stay as faint as promised, the middle of a
/// white page is untouched, nothing moves, and the two gray patterns give the same light.
final class MacGlassTests: XCTestCase {
    private let w = 1200, h = 800
    private var device: MTLDevice!
    private var renderer: RetroRenderer!

    override func setUpWithError() throws {
        guard let dev = MTLCreateSystemDefaultDevice() else { throw XCTSkip("no Metal device") }
        device = dev
        renderer = try RetroRenderer(device: dev)
        renderer.vignetteIntensity = 0
    }

    private func render(_ id: String, _ px: [UInt8], _ w: Int, _ h: Int, intensity: Float = 1) throws -> [UInt8] {
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false)
        desc.usage = [.shaderRead]
        let tex = try XCTUnwrap(device.makeTexture(descriptor: desc))
        tex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: px, bytesPerRow: w * 4)
        try renderer.loadShader(named: id)
        renderer.intensity = intensity
        let image = try XCTUnwrap(renderer.renderToImage(sourceTexture: tex, viewportSize: CGSize(width: w, height: h)))
        let cg = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        return [UInt8](try XCTUnwrap(cg.dataProvider?.data) as Data)
    }

    private func flat(_ v: UInt8) -> [UInt8] { (0..<w * h).flatMap { _ in [v, v, v, 255] } }

    func testGlassDarkensOnlyTheRimAndNeverMoves() throws {
        let white = try render("mac-glass-lite", flat(255), w, h)
        XCTAssertFalse(renderer.isAnimated, "drawn once, not 30 times a second")
        func at(_ x: Int, _ y: Int) -> Int { Int(white[(y * w + x) * 4]) }
        let rim = h * 4 / 100 + 1
        for y in stride(from: rim, to: h - rim, by: 7) {
            for x in stride(from: rim, to: w - rim, by: 7) where at(x, y) != 255 { return XCTFail("white touched at \(x), \(y)") }
        }
        for (x, y) in [(0, h / 2), (w - 1, h / 2), (w / 2, h - 1)] { XCTAssertEqual(at(x, y), 250, accuracy: 1) }   // 2 %
        XCTAssertGreaterThanOrEqual(white.min() ?? 0, 244, "never more than 4 %, in the corners")
        XCTAssertEqual(white, try render("mac-glass-bw-lite", flat(255), w, h), "the gray one is the same glass")

        let black = try render("mac-glass-lite", flat(0), w, h)
        XCTAssertLessThanOrEqual((0..<w * h).map { black[$0 * 4] }.max() ?? 9, 3, "the sheen stays under 1 %")
        XCTAssertEqual(black[((h / 2) * w + w / 2) * 4], 0, "and in the upper part")
        XCTAssertEqual(try render("mac-glass-lite", flat(90), w, h, intensity: 0), flat(90))
    }

    func testGrayPatternsGiveTheSameLight() throws {
        let theme = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/Themes/MacOS6-Classic.retromactheme")
        let config = try JSONDecoder().decode(DockThemeConfig.self, from: Data(contentsOf: theme.appendingPathComponent("theme.json")))
        XCTAssertEqual(config.wallpaper, "wallpaper-gray-soft.png")
        XCTAssertEqual(config.wallpapers?.first?.file, config.wallpaper, "the list starts with the theme's own")
        XCTAssertEqual(config.defaultPreset, "mac-glass-bw-lite")
        XCTAssertTrue(PresetRegistry.liteIDs.contains("mac-glass-bw-lite"), "and needs no screen recording")
        func light(_ file: String) throws -> Double {
            XCTAssertTrue(config.wallpapers?.contains { $0.file == file } == true, file)
            let rep = try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: theme.appendingPathComponent(file))))
            XCTAssertEqual(rep.pixelsWide, 8); XCTAssertEqual(rep.pixelsHigh, 8); XCTAssertEqual(rep.size.width, 8, accuracy: 0.01)
            var sum = 0.0
            for i in 0..<64 {
                var p = [Int](repeating: 0, count: 4)
                rep.getPixel(&p, atX: i % 8, y: i / 8)
                let v = Double(p[0]) / 255
                sum += v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
            }
            return sum / 64
        }
        XCTAssertEqual(try light("wallpaper-gray.png"), 0.5, accuracy: 0.001)
        XCTAssertEqual(try light("wallpaper-gray-soft.png"), 0.5, accuracy: 0.005)
    }

    // MARK: - The comparison (79, Entscheidungstest): A noir, B glass, C glass and window light

    /// Set RETROMAC_SNAPSHOT_DIR to write A, B, B in gray and C at 1x and 2x.
    func testWriteComparison() throws {
        guard let dir = ProcessInfo.processInfo.environment["RETROMAC_SNAPSHOT_DIR"] else { throw XCTSkip("no snapshot directory") }
        let theme = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/Themes/MacOS6-Classic.retromactheme")
        CTFontManagerRegisterFontURLs([theme.appendingPathComponent("fonts/Chicago-12.ttf") as CFURL, theme.appendingPathComponent("fonts/Geneva12-Medium.ttf") as CFURL] as CFArray, .process, true, nil)
        let boot = WelcomeSplashView(frame: NSRect(x: 0, y: 0, width: 1280, height: 800))
        let bootRep = try XCTUnwrap(boot.bitmapImageRepForCachingDisplay(in: boot.bounds))
        boot.cacheDisplay(in: boot.bounds, to: bootRep)
        try XCTUnwrap(bootRep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: dir).appendingPathComponent("79-boot.png"))
        for scale in [1, 2] {
            for (name, tile, shader, gray, glow) in [
                ("A-noir", "wallpaper-tile", "bw-noir", false, false),
                ("B-glass", "wallpaper-gray", "mac-glass-lite", false, false),
                ("B-glass-soft", "wallpaper-gray-soft", "mac-glass-lite", false, false),
                ("B-glass-soft-bw", "wallpaper-gray-soft", "mac-glass-bw-lite", true, false),
                ("C-glass-soft-bw-light", "wallpaper-gray-soft", "mac-glass-bw-lite", true, true),
            ] {
                let pw = 1280 * scale, ph = 800 * scale
                var px = [UInt8](repeating: 0, count: pw * ph * 4)
                let ctx = try XCTUnwrap(CGContext(data: &px, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: pw * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                ctx.translateBy(x: 0, y: CGFloat(ph)); ctx.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
                let cell = try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: theme.appendingPathComponent(tile + ".png")))?.cgImage)
                scene(ctx, tile: cell, glow: glow)
                NSGraphicsContext.restoreGraphicsState()
                if gray {   // what macOS's grayscale filter does, near enough for a picture
                    for i in stride(from: 0, to: px.count, by: 4) {
                        let l = UInt8(0.2126 * Double(px[i]) + 0.7152 * Double(px[i + 1]) + 0.0722 * Double(px[i + 2]))
                        px[i] = l; px[i + 1] = l; px[i + 2] = l
                    }
                }
                var out = try render(shader, px, pw, ph)
                let rep = try XCTUnwrap(CGContext(data: &out, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: pw * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage())
                let png = try XCTUnwrap(NSBitmapImageRep(cgImage: rep).representation(using: .png, properties: [:]))
                try png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("79-\(name)@\(scale)x.png"))
            }
        }
    }

    /// An almost empty desktop, a text window, an inactive one with colored states, a chosen file.
    private func scene(_ c: CGContext, tile: CGImage, glow: Bool) {
        let all = NSRect(x: 0, y: 0, width: 1280, height: 800)
        c.interpolationQuality = .none
        c.draw(tile, in: CGRect(x: 0, y: 0, width: 8, height: 8), byTiling: true)
        let status = NSRect(x: 560, y: 90, width: 420, height: 250), text = NSRect(x: 90, y: 250, width: 560, height: 400)
        if glow {
            for r in [status, text] {
                NSGraphicsContext.saveGraphicsState()
                let s = NSShadow(); s.shadowColor = NSColor(white: 1, alpha: 0.12); s.shadowBlurRadius = 26; s.set()
                NSColor.white.setFill(); r.fill()
                NSGraphicsContext.restoreGraphicsState()
            }
        }
        func write(_ s: String, _ x: CGFloat, _ y: CGFloat, _ font: NSFont, _ color: NSColor = .black) {
            (s as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [.font: font, .foregroundColor: color])
        }
        func window(_ r: NSRect, _ title: String, active: Bool) {
            NSColor.white.setFill(); r.fill()
            let bar = NSRect(x: r.minX, y: r.minY, width: r.width, height: 20)
            System6Chrome.titleBar(bar, active: active)
            System6Chrome.titlePlaque(title, bar: bar, font: System6Chrome.titleFont, active: active)
            if active { System6Chrome.closeBox(NSRect(x: bar.minX + 8, y: bar.minY + 3, width: 14, height: 14)) }
            NSColor.black.setFill(); NSRect(x: r.minX, y: bar.maxY, width: r.width, height: 1).fill()
            System6Chrome.windowFrame(r)
        }
        NSColor.white.setFill(); NSRect(x: 0, y: 0, width: all.width, height: 20).fill()
        NSColor.black.setFill(); NSRect(x: 0, y: 20, width: all.width, height: 1).fill()
        for (i, m) in ["File", "Edit", "View", "Special"].enumerated() { write(m, 40 + CGFloat(i) * 52, 3, System6Chrome.titleFont, i == 3 ? System6Chrome.inactiveText : .black) }

        window(status, "Status", active: false)
        for (i, (s, col)) in [("Payment failed", NSColor.systemRed), ("Waiting for approval", .systemOrange), ("Paid", .systemGreen), ("Details", .systemBlue)].enumerated() {
            let y = status.minY + 40 + CGFloat(i) * 46
            col.setFill(); NSRect(x: status.minX + 190, y: y, width: 14, height: 14).fill()
            write(s, status.minX + 214, y - 1, .systemFont(ofSize: 13), col)
        }
        window(text, "Read Me", active: true)
        var y = text.minY + 34
        for size in [10, 11, 12, 13] as [CGFloat] {
            for f in [NSFont.systemFont(ofSize: size), NSFont(name: "Geneva", size: size) ?? .systemFont(ofSize: size)] {
                write("\(Int(size)) pt  These seas are vast: e a s c o, rn m, 1 l I, disabled below.", text.minX + 16, y, f); y += size + 8
            }
            write("Disabled entry, easel, essay", text.minX + 16, y, .systemFont(ofSize: size), NSColor(white: 0.6, alpha: 1)); y += size + 12
        }
        NSColor.black.setFill(); NSRect(x: text.minX + 300, y: text.minY + 34, width: 1, height: 14).fill()

        for (i, chosen) in [false, true].enumerated() {
            let r = NSRect(x: 1180, y: 60 + CGFloat(i) * 80, width: 32, height: 32)
            (chosen ? NSColor.black : .white).setFill(); r.fill()
            (chosen ? NSColor.white : .black).setStroke(); NSBezierPath(rect: r.insetBy(dx: 3.5, dy: 7.5)).stroke()
            let label = NSRect(x: r.minX - 18, y: r.maxY + 3, width: 68, height: 14)
            (chosen ? NSColor.black : .white).setFill(); label.fill()
            write(chosen ? "Chosen" : "Disk", label.minX + 10, label.minY, NSFont(name: "Geneva", size: 10) ?? .systemFont(ofSize: 10), chosen ? .white : .black)
        }
    }
}
