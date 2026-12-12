import ImageIO
import Metal
import simd
import XCTest
@testable import RetroMac

/// Lastenheft 58a, S01 and S02. With RETROMAC_SNAPSHOT_DIR set both are drawn to
/// pixel-errors.png and image-retention.png over a blue-to-grey ramp and a mid grey.
final class BrokenScreensTests: XCTestCase {
    /// S02: half after 25 s, a quarter after 50 s, gone after two minutes.
    func testImageRetentionFades() {
        XCTAssertEqual(CRTLiteOverlay.retentionOpacity(after: 0), 1)
        XCTAssertEqual(CRTLiteOverlay.retentionOpacity(after: 25), 0.5, accuracy: 0.001)
        XCTAssertEqual(CRTLiteOverlay.retentionOpacity(after: 50), 0.25, accuracy: 0.001)
        XCTAssertEqual(CRTLiteOverlay.retentionOpacity(after: 120), 0)
    }

    /// S01: at full strength short bright segments in the top left only, on a blue midtone, and
    /// none on black. Zero strength is NewShaderTests' job.
    func testPixelErrorsSitInTheTopLeftOnMidtones() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("no Metal device") }
        let blue: [UInt8] = [200, 120, 40, 255]   // BGRA, a mid blue
        let black: [UInt8] = [0, 0, 0, 255]
        let out = try render(device, fill: blue, strength: 1)
        func changed(_ x0: Int, _ y0: Int) -> Int {
            var n = 0
            for y in y0..<(y0 + 64) { for x in x0..<(x0 + 64) where out[(y * 256 + x) * 4 + 2] != blue[2] { n += 1 } }
            return n
        }
        XCTAssertGreaterThan(changed(8, 8), 64 * 64 / 20, "segments in the top left")
        XCTAssertLessThan(changed(8, 8), 64 * 64 / 3)
        XCTAssertEqual(changed(190, 190), 0, "nothing in the bottom right")
        XCTAssertEqual(try render(device, fill: black, strength: 1), Array(repeating: black, count: 256 * 256).flatMap { $0 })
    }

    func testSnapshots() throws {
        guard let dir = ProcessInfo.processInfo.environment["RETROMAC_SNAPSHOT_DIR"],
              let device = MTLCreateSystemDefaultDevice() else { return }
        let size = 683
        // Blue on the left fading to grey on the right, black and white strips at the bottom.
        var ramp = [UInt8]()
        for y in 0..<size { for x in 0..<size {
            let t = Double(x) / Double(size)
            if y > size - 40 { ramp += x < size / 2 ? [0, 0, 0, 255] : [255, 255, 255, 255]; continue }
            ramp += [UInt8(200 - 72 * t), UInt8(120 + 8 * t), UInt8(40 + 88 * t), 255]
        } }
        try save(render(device, pixels: ramp, size: size, strength: 1), size, to: "\(dir)/pixel-errors.png")
        let grey = Array(repeating: [UInt8](arrayLiteral: 128, 128, 128, 255), count: size * size).flatMap { $0 }
        for layout in [Float(0), 1, 2] {
            let ghost = try render(device, pixels: [UInt8](repeating: 0, count: size * size * 4), size: size, strength: 1,
                                   preset: "lcd-image-retention", layout: layout)
            // Laid over the grey as the overlay window is, with the contrast raised tenfold to see it.
            var out = grey
            for i in stride(from: 0, to: out.count, by: 4) {
                let a = Double(ghost[i + 3]) / 255
                for c in 0..<3 { out[i + c] = UInt8(max(0, min(255, 128 + 10 * a * (Double(ghost[i + c]) - 128)))) }
            }
            try save(out, size, to: "\(dir)/image-retention-\(Int(layout)).png")
        }
    }

    private func save(_ bgra: [UInt8], _ size: Int, to path: String) throws {
        var rgba = bgra
        for i in stride(from: 0, to: rgba.count, by: 4) { rgba.swapAt(i, i + 2) }
        let ctx = try XCTUnwrap(CGContext(data: &rgba, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try XCTUnwrap(ctx.makeImage())
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, nil); CGImageDestinationFinalize(dest)
    }

    private func render(_ device: MTLDevice, fill: [UInt8], strength: Float) throws -> [UInt8] {
        try render(device, pixels: Array(repeating: fill, count: 256 * 256).flatMap { $0 }, size: 256, strength: strength)
    }

    private func render(_ device: MTLDevice, pixels: [UInt8], size: Int, strength: Float,
                        preset: String = "lcd-pixel-errors", layout: Float = 0) throws -> [UInt8] {
        let queue = try XCTUnwrap(device.makeCommandQueue())
        let library = try device.makeLibrary(source: PresetRegistry.source(named: preset), options: nil)
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = library.makeFunction(name: "vertex_main")
        desc.fragmentFunction = library.makeFunction(name: "fragment_main")
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        let pipeline = try device.makeRenderPipelineState(descriptor: desc)
        let vertices: [Float] = [-1, -1, 0, 1, 1, -1, 1, 1, -1, 1, 0, 0, 1, 1, 1, 0]
        let vbuf = try XCTUnwrap(device.makeBuffer(bytes: vertices, length: vertices.count * 4))
        let sampler = try XCTUnwrap(device.makeSamplerState(descriptor: MTLSamplerDescriptor()))
        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: size, height: size, mipmapped: false)
        td.usage = [.renderTarget, .shaderRead]
        let source = try XCTUnwrap(device.makeTexture(descriptor: td)), target = try XCTUnwrap(device.makeTexture(descriptor: td))
        source.replace(region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0, withBytes: pixels, bytesPerRow: size * 4)
        let s = Float(size)
        var u = ShaderUniforms(mvp: matrix_identity_float4x4, outputSize: SIMD4(s, s, 1 / s, 1 / s), sourceSize: SIMD4(s, s, 1 / s, 1 / s),
                               originalSize: SIMD4(s, s, 1 / s, 1 / s), finalViewportSize: SIMD4(s, s, 1 / s, 1 / s),
                               frameCount: 1, frameDirection: 1, intensity: strength, layout: layout)
        let cb = try XCTUnwrap(queue.makeCommandBuffer())
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = target; rp.colorAttachments[0].loadAction = .clear; rp.colorAttachments[0].storeAction = .store
        let enc = try XCTUnwrap(cb.makeRenderCommandEncoder(descriptor: rp))
        enc.setRenderPipelineState(pipeline)
        enc.setVertexBuffer(vbuf, offset: 0, index: 0)
        enc.setVertexBytes(&u, length: MemoryLayout<ShaderUniforms>.size, index: 1)
        enc.setFragmentBytes(&u, length: MemoryLayout<ShaderUniforms>.size, index: 0)
        enc.setFragmentTexture(source, index: 0)
        enc.setFragmentSamplerState(sampler, index: 0)
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        enc.endEncoding()
        cb.commit(); cb.waitUntilCompleted()
        var out = [UInt8](repeating: 0, count: size * size * 4)
        target.getBytes(&out, bytesPerRow: size * 4, from: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0)
        return out
    }
}
