import XCTest
import Metal
@testable import RetroMac

/// The Christmas shaders: CRT Mattias and the three damage looks. Rendered offscreen over a
/// synthetic picture and checked byte for byte, because "intensity 0 is the original" and "the
/// stain stays on its side" are promises a user relies on to keep working through the effect.
final class NewShaderTests: XCTestCase {

    static let newIDs = ["crt-mattias-style", "water-damage", "lcd-broken", "crt-damage", "crt-damage-broken", "crt-worn",
                         "lcd-pixel-errors", "lcd-image-retention"]

    private var device: MTLDevice!
    private var renderer: RetroRenderer!
    private var sourceBytes: [UInt8] = []

    override func setUpWithError() throws {
        guard let dev = MTLCreateSystemDefaultDevice() else { throw XCTSkip("no Metal device") }
        device = dev
        renderer = try RetroRenderer(device: dev)
        renderer.vignetteIntensity = 0
    }

    /// An opaque picture with structure in every channel: gradients plus a checkerboard.
    private func testTexture(width: Int = 320, height: Int = 200, white: Bool = false) -> MTLTexture {
        var px = [UInt8](repeating: 255, count: width * height * 4)
        if !white {
            for y in 0..<height {
                for x in 0..<width {
                    let i = (y * width + x) * 4
                    let check: UInt8 = ((x / 8 + y / 8) % 2 == 0) ? 60 : 0
                    px[i] = UInt8(x * 255 / (width - 1))
                    px[i + 1] = UInt8(y * 255 / (height - 1))
                    px[i + 2] = 255 &- UInt8(x * 255 / (width - 1)) &- check
                }
            }
        }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width,
                                                            height: height, mipmapped: false)
        desc.usage = [.shaderRead]
        let tex = device.makeTexture(descriptor: desc)!
        tex.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
                    withBytes: px, bytesPerRow: width * 4)
        sourceBytes = px
        return tex
    }

    /// RGBA bytes, top row first.
    private func render(_ id: String, _ tex: MTLTexture, intensity: Float) throws -> [UInt8] {
        try renderer.loadShader(named: id)
        renderer.intensity = intensity
        let image = try XCTUnwrap(renderer.renderToImage(sourceTexture: tex,
                                                         viewportSize: CGSize(width: tex.width, height: tex.height)))
        let cg = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let data = try XCTUnwrap(cg.dataProvider?.data) as Data
        return [UInt8](data)
    }

    func testIntensityZeroIsTheSource() throws {
        let tex = testTexture()
        for id in Self.newIDs {
            XCTAssertEqual(try render(id, tex, intensity: 0), sourceBytes, "\(id) changes the picture at intensity 0")
        }
    }

    func testWaterDamageLeavesTheLeftSixtyFivePercentAlone() throws {
        let tex = testTexture()
        let plain = try render("water-damage", tex, intensity: 0)
        let damaged = try render("water-damage", tex, intensity: 1)
        XCTAssertNotEqual(plain, damaged, "water damage draws nothing at full intensity")
        let w = tex.width
        let zoneStart = Int((Double(w) * 0.65).rounded(.down)) - 1   // the zone is the right 35 %
        for y in 0..<tex.height {
            for x in 0..<zoneStart {
                let i = (y * w + x) * 4
                if plain[i..<i + 4] != damaged[i..<i + 4] {
                    return XCTFail("water damage touched (\(x), \(y)), outside its zone")
                }
            }
        }
    }

    func testDamageIsDeterministicForAFrame() throws {
        let tex = testTexture()
        for id in Self.newIDs {
            XCTAssertEqual(try render(id, tex, intensity: 1), try render(id, tex, intensity: 1),
                           "\(id) differs between two renders of the same frame")
        }
    }

    func testCRTDamageTakesTheRedAway() throws {
        let tex = testTexture(white: true)
        let out = try render("crt-damage", tex, intensity: 1)
        let i = (tex.height / 3 * tex.width + tex.width / 2) * 4
        XCTAssertLessThan(out[i], 110, "red should be mostly gone on white")
        XCTAssertGreaterThan(out[i + 1], 200, "green should survive")
        let broken = try render("crt-damage-broken", tex, intensity: 1)
        XCTAssertGreaterThan(broken[i], 200, "Broken CRT keeps the red: no cyan cast")
    }

    /// Worn, but still in use: the wear is at the rim, the middle stays even and bright to read in.
    func testWornCRTKeepsTheMiddleReadable() throws {
        let tex = testTexture(width: 1600, height: 1000, white: true)
        let out = try render("crt-worn", tex, intensity: 1)
        func px(_ x: Int, _ y: Int) -> [Int] { (0..<3).map { Int(out[(y * tex.width + x) * 4 + $0]) } }
        let middle = px(800, 501)
        XCTAssertGreaterThan(middle.min()!, 195, "the middle is too dark")
        for x in stride(from: 560, through: 1040, by: 1) {
            for (a, b) in zip(px(x, 501), middle) { XCTAssertEqual(a, b, accuracy: 10, "a mark in the middle at \(x)") }
        }
        let corner = px(1560, 42)
        XCTAssertGreaterThan(corner[0] - corner[1], 25, "the magnet stain is missing")
        XCTAssertFalse(PresetRegistry.moves(try BuiltinShaders.source(for: "crt-worn")), "a still shader rests with a still picture")
    }

    func testNewShadersArePremium() {
        for id in Self.newIDs {
            XCTAssertFalse(LicenseManager.freePresetIDs.contains(id), "\(id) must stay behind the paywall")
        }
    }

    /// The Lite group in the registry is the one list; the menus derive from it. What stays by
    /// hand is the wallpaper fallback, and every Lite preset needs one or the wallpaper silently
    /// shows zfast CRT instead.
    func testLiteListsAgree() {
        let registry = PresetRegistry.liteIDs
        XCTAssertEqual(Set(PresetRegistry.categorizedPresets.first { $0.0 == .broken }?.1.map(\.id) ?? []),
                       ["lcd-broken-lite", "water-damage", "lcd-broken", "crt-damage", "crt-damage-broken", "crt-worn",
                        "lcd-pixel-errors", "lcd-image-retention"], "the broken screens have their own group")
        XCTAssertTrue(registry.contains("water-damage"))
        XCTAssertTrue(registry.contains("lcd-macbook"))
        XCTAssertEqual(AppDelegate.litePresetIDs, registry)
        XCTAssertEqual(Set(LiteShaderPicker.liteShaders.map(\.id)), registry)
        XCTAssertEqual(Set(AppDelegate.liteToFullPreset.keys), registry)
        for (lite, full) in AppDelegate.liteToFullPreset {
            XCTAssertTrue(BuiltinShaders.allPresetIDs.contains(full), "\(lite) falls back to unknown \(full)")
        }
    }
}
