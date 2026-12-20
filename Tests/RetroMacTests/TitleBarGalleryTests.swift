import AppKit
import XCTest
@testable import RetroMac

/// Draws every title bar style, front and behind, with the shipped drawing code, and checks each
/// picture has something in it. With RETROMAC_GALLERY=<folder> it also writes the pictures and a
/// gallery.html beside them (Scripts/render-gallery.sh); see docs/fidelity/README.md.
final class TitleBarGalleryTests: XCTestCase {
    /// The old Macs' faces, which the app has and the test runner does not.
    private static let fonts = ["Fonts/ClioSans97-RetroMac.otf", "Themes/MacOS6-Classic.retromactheme/fonts/Chicago-12.ttf"].map {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/" + $0)
    }
    override func setUp() { for f in Self.fonts { CTFontManagerRegisterFontsForURL(f as CFURL, .process, nil) } }
    override func tearDown() { for f in Self.fonts { CTFontManagerUnregisterFontsForURL(f as CFURL, .process, nil) } }

    func testEveryTitleBarDrawsAndTheGalleryIsWritten() throws {
        let out = ProcessInfo.processInfo.environment["RETROMAC_GALLERY"].map { URL(fileURLWithPath: $0) }
        if let out { try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true) }
        var rows: [String] = []
        for style in TitleBarOverlayController.Style.allCases where style.isBar {
            var cells: [String] = []
            for front in [true, false] {
                let size = NSSize(width: 420, height: TitleBarOverlayController.stripHeight(style))
                let view = TitleBarOverlayView(frame: NSRect(origin: .zero, size: size))
                view.configure(style: style, title: "Untitled — TextEdit", icon: nil, isFront: front,
                               lights: [:], deadZoneWidth: 0, zoomed: false)
                view.configure(pill: .hide)   // a window with its toolbar showing
                let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
                view.cacheDisplay(in: view.bounds, to: rep)
                XCTAssertGreaterThan(Self.distinctColours(rep), 1, "\(style) front=\(front) draws nothing")
                guard let out else { continue }
                let name = "titlebar-\(style)-\(front ? "front" : "behind").png"
                try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: out.appendingPathComponent(name))
                cells.append("<figure><img src=\"\(name)\" width=\"\(Int(size.width))\"><figcaption>\(front ? "front" : "behind")</figcaption></figure>")
            }
            rows.append("<section><h2>\(style)</h2>\(cells.joined())</section>")
        }
        guard let out else { return }
        let html = """
        <!doctype html><meta charset="utf-8"><title>RetroMac title bars</title>
        <style>body{font:13px -apple-system,sans-serif;background:#808080;color:#fff;margin:24px}
        section{margin-bottom:20px}h2{font-size:13px;margin:0 0 6px}figure{display:inline-block;margin:0 16px 0 0}
        img{image-rendering:pixelated;display:block}figcaption{font-size:11px;opacity:.8}</style>
        <h1>Title bars, as the shipped code draws them</h1>
        \(rows.joined(separator: "\n"))
        """
        try html.write(to: out.appendingPathComponent("gallery.html"), atomically: true, encoding: .utf8)
    }

    // MARK: Reference pictures

    /// Every bar style, front and behind, at 1x, pixel for pixel against the picture kept in
    /// Tests/TitleBarGolden. A difference fails and leaves the new picture and a difference
    /// picture (changed pixels red) in the temporary folder named in the failure. A change made on
    /// purpose is taken over with RETROMAC_REGEN_GOLDEN=1; so is a new macOS that draws text
    /// differently, after a look at the pictures.
    func testEveryTitleBarMatchesItsReferencePicture() throws {
        let golden = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("TitleBarGolden")
        let regenerate = ProcessInfo.processInfo.environment["RETROMAC_REGEN_GOLDEN"] == "1"
        let failures = FileManager.default.temporaryDirectory.appendingPathComponent("retromac-golden")
        if regenerate { try FileManager.default.createDirectory(at: golden, withIntermediateDirectories: true) }
        for style in TitleBarOverlayController.Style.allCases where style.isBar {
            for front in [true, false] {
                let name = "titlebar-\(style)-\(front ? "front" : "behind").png"
                let actual = try Self.pixels(Self.render(style, front: front))
                let file = golden.appendingPathComponent(name)
                if regenerate { try Self.png(actual).write(to: file); continue }
                guard let data = try? Data(contentsOf: file), let rep = NSBitmapImageRep(data: data), let cg = rep.cgImage else {
                    XCTFail("\(name): no reference picture; make it with RETROMAC_REGEN_GOLDEN=1"); continue
                }
                let expected = try Self.pixels(cg)
                guard expected.width == actual.width, expected.height == actual.height else {
                    XCTFail("\(name): \(actual.width)×\(actual.height), the reference is \(expected.width)×\(expected.height)"); continue
                }
                var diff = actual
                var changed = 0
                for i in stride(from: 0, to: actual.bytes.count, by: 4) {
                    let same = (0..<4).allSatisfy { abs(Int(actual.bytes[i + $0]) - Int(expected.bytes[i + $0])) <= 1 }
                    if !same { changed += 1; diff.bytes.replaceSubrange(i..<i + 4, with: [255, 0, 0, 255]) }
                }
                guard changed > 0 else { continue }
                try FileManager.default.createDirectory(at: failures, withIntermediateDirectories: true)
                try Self.png(actual).write(to: failures.appendingPathComponent(name))
                try Self.png(diff).write(to: failures.appendingPathComponent("diff-" + name))
                XCTFail("\(name): \(changed) pixels differ; see \(failures.path)")
            }
        }
    }

    /// The bar as the overlay draws it, at 1x whatever the screen.
    private static func render(_ style: TitleBarOverlayController.Style, front: Bool) throws -> CGImage {
        let size = NSSize(width: 420, height: TitleBarOverlayController.stripHeight(style))
        let view = TitleBarOverlayView(frame: NSRect(origin: .zero, size: size))
        view.configure(style: style, title: "Untitled — TextEdit", icon: nil, isFront: front,
                       lights: [:], deadZoneWidth: 0, zoomed: false)
        view.configure(pill: .hide)   // a window with its toolbar showing
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = size
        view.cacheDisplay(in: view.bounds, to: rep)
        return try XCTUnwrap(rep.cgImage)
    }

    /// RGBA bytes in sRGB, premultiplied, the same layout for a rendered and a loaded picture.
    private struct Pixels { let width: Int, height: Int; var bytes: [UInt8] }
    private static func pixels(_ image: CGImage) throws -> Pixels {
        var p = Pixels(width: image.width, height: image.height, bytes: [UInt8](repeating: 0, count: image.width * image.height * 4))
        let drawn = p.bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        XCTAssertTrue(drawn)
        return p
    }
    private static func png(_ p: Pixels) throws -> Data {
        var bytes = p.bytes
        let image = try bytes.withUnsafeMutableBytes { buffer in
            try XCTUnwrap(CGContext(data: buffer.baseAddress, width: p.width, height: p.height, bitsPerComponent: 8,
                                    bytesPerRow: p.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage())
        }
        return try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
    }

    /// Up to a few distinct colours: a blank or single-colour picture has one.
    private static func distinctColours(_ rep: NSBitmapImageRep) -> Int {
        var seen = Set<UInt32>()
        for y in stride(from: 0, to: rep.pixelsHigh, by: 2) {
            for x in stride(from: 0, to: rep.pixelsWide, by: 3) {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                seen.insert(UInt32(c.redComponent * 255) << 24 | UInt32(c.greenComponent * 255) << 16
                            | UInt32(c.blueComponent * 255) << 8 | UInt32(c.alphaComponent * 255))
                if seen.count > 4 { return seen.count }
            }
        }
        return seen.count
    }
}
