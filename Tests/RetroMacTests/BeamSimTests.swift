import XCTest
import Metal
import simd
@testable import RetroMac

/// The CRT Beam Simulator's host side: when it may run, where the beam is, the frame ring, and a
/// short offscreen run of the shader itself through the same ring and timing the renderer uses.
final class BeamSimTests: XCTestCase {

    func testOnlyOfferedFrom120Hz() {
        XCTAssertFalse(BeamSim.isAvailable(maximumFramesPerSecond: 60))
        XCTAssertTrue(BeamSim.isAvailable(maximumFramesPerSecond: 100), "a 100 Hz monitor scans a 50 Hz tube")
        XCTAssertFalse(BeamSim.isAvailable(maximumFramesPerSecond: 90))
        XCTAssertEqual(BeamSim.framesPerHz(refresh: 100, measuredRate: 100), 2)
        XCTAssertTrue(BeamSim.isAvailable(maximumFramesPerSecond: 120))
        XCTAssertTrue(BeamSim.isAvailable(maximumFramesPerSecond: 144))
    }

    func testFramesPerHzFallsBackToThePlainPictureBelowTwo() {
        XCTAssertEqual(BeamSim.framesPerHz(refresh: 120, measuredRate: 119), 2)
        XCTAssertEqual(BeamSim.framesPerHz(refresh: 240, measuredRate: 240), 4)
        XCTAssertEqual(BeamSim.framesPerHz(refresh: 144, measuredRate: 144), 2.4, accuracy: 1e-9)
        XCTAssertEqual(BeamSim.framesPerHz(refresh: 60, measuredRate: 60), 1)
        // Asked for 120, drawing at 60 (Low Power Mode): no beam.
        XCTAssertEqual(BeamSim.framesPerHz(refresh: 120, measuredRate: 60), 1)
    }

    func testAntiRetentionSlewOnlyOnEvenWholeNumbers() {
        XCTAssertEqual(BeamSim.effectiveFramesPerHz(2), 2.001, accuracy: 1e-12)
        XCTAssertEqual(BeamSim.effectiveFramesPerHz(4), 4.001, accuracy: 1e-12)
        XCTAssertEqual(BeamSim.effectiveFramesPerHz(3), 3)
        XCTAssertEqual(BeamSim.effectiveFramesPerHz(2.4), 2.4)
    }

    func testSubFrameTiming() {
        let t = (0..<6).map { BeamSim.timing(frame: UInt64($0), effectiveFramesPerHz: 2) }
        XCTAssertEqual(t.map(\.hzCounter), [0, 0, 1, 1, 2, 2])
        XCTAssertEqual(t.map(\.rasterPos), [0, 0.5, 0, 0.5, 0, 0.5])
        let t4 = (0..<4).map { BeamSim.timing(frame: UInt64($0), effectiveFramesPerHz: 4).rasterPos }
        XCTAssertEqual(t4, [0, 0.25, 0.5, 0.75])
    }

    /// With the 0.001 slew a tube refresh spans two panel refreshes, except one in every 2001
    /// panel refreshes that spans three; that one is what walks the phase across both LCD polarities.
    func testSlewStretchesOneRefreshInTwoThousand() {
        var spans: [UInt64: Int] = [:]
        for n in 0..<4002 { spans[BeamSim.timing(frame: UInt64(n), effectiveFramesPerHz: 2.001).hzCounter, default: 0] += 1 }
        let complete = spans.filter { $0.key < spans.keys.max()! }
        XCTAssertEqual(complete.values.filter { $0 == 3 }.count, 2)   // tube Hz 0 and one ~2001 refreshes later
        XCTAssertTrue(complete.values.allSatisfy { $0 == 2 || $0 == 3 })
    }

    func testRingAgesEveryPictureByOne() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { throw XCTSkip("no Metal device") }
        let source = try XCTUnwrap(makeTexture(device, 8, 8))
        let ring = try XCTUnwrap(BeamFrameRing(device: device, like: source))
        XCTAssertNil(ring.hzCounter)
        let before = ring.textures
        let cb = try XCTUnwrap(queue.makeCommandBuffer())
        ring.push(source, hz: 7, commandBuffer: cb)
        cb.commit(); cb.waitUntilCompleted()
        XCTAssertTrue(ring.textures[0] === before[2], "the oldest texture takes the new picture")
        XCTAssertTrue(ring.textures[1] === before[0])
        XCTAssertTrue(ring.textures[2] === before[1])
        XCTAssertEqual(ring.hzCounter, 7)
        XCTAssertTrue(ring.matches(source))
        XCTAssertFalse(ring.matches(try XCTUnwrap(makeTexture(device, 16, 8))))
    }

    func testIsPremiumAndInTheCRTGroup() {
        XCTAssertFalse(LicenseManager.freePresetIDs.contains(BeamSim.presetID))
        let crt = PresetRegistry.categorizedPresets.first { $0.0 == .crt }?.1 ?? []
        XCTAssertTrue(crt.contains { $0.id == BeamSim.presetID })
        XCTAssertTrue(BuiltinShaders.allPresetIDs.contains(BeamSim.presetID))
    }

    /// The shader at 120 Hz (2 refreshes per tube Hz, real history because of the slew): a white
    /// bar 8 rows tall moves down 8 rows per tube refresh over black, 64x64. Checks the two things
    /// that make it a beam rather than a filter — each refresh lights only the band the beam is
    /// passing, and over one tube refresh a static pixel gets its whole (gain-scaled) light — and
    /// prints the sequence.
    func testOffscreenSequenceAtTwoFramesPerHz() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { throw XCTSkip("no Metal device") }
        let size = 64
        let library = try device.makeLibrary(source: PresetRegistry.source(named: BeamSim.presetID), options: nil)
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = library.makeFunction(name: "vertex_main")
        desc.fragmentFunction = library.makeFunction(name: "fragment_main")
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        let pipeline = try device.makeRenderPipelineState(descriptor: desc)
        let vertices: [Float] = [-1, -1, 0, 1, 1, -1, 1, 1, -1, 1, 0, 0, 1, 1, 1, 0]
        let vbuf = try XCTUnwrap(device.makeBuffer(bytes: vertices, length: vertices.count * 4))
        let sdesc = MTLSamplerDescriptor()
        sdesc.minFilter = .nearest; sdesc.magFilter = .nearest
        let sampler = try XCTUnwrap(device.makeSamplerState(descriptor: sdesc))
        let target = try XCTUnwrap(makeTexture(device, size, size, usage: [.renderTarget, .shaderRead]))
        let source = try XCTUnwrap(makeTexture(device, size, size))
        let ring = try XCTUnwrap(BeamFrameRing(device: device, like: source))

        let f = BeamSim.effectiveFramesPerHz(BeamSim.framesPerHz(refresh: 120, measuredRate: 120))
        var rowsPerRefresh: [[Float]] = []
        for n in 0..<8 {
            let t = BeamSim.timing(frame: UInt64(n), effectiveFramesPerHz: f)
            let cb = try XCTUnwrap(queue.makeCommandBuffer())
            if ring.hzCounter != t.hzCounter {
                fillBar(source, top: Int(t.hzCounter) * 8 % size, height: 8)
                ring.push(source, hz: t.hzCounter, commandBuffer: cb)
            }
            var uniforms = ShaderUniforms(mvp: matrix_identity_float4x4,
                                          outputSize: SIMD4(Float(size), Float(size), 1 / Float(size), 1 / Float(size)),
                                          sourceSize: SIMD4(Float(size), Float(size), 1 / Float(size), 1 / Float(size)),
                                          originalSize: SIMD4(Float(size), Float(size), 1 / Float(size), 1 / Float(size)),
                                          finalViewportSize: SIMD4(Float(size), Float(size), 1 / Float(size), 1 / Float(size)),
                                          frameCount: UInt32(n), frameDirection: 1, intensity: 1)
            var params = BeamParams(effectiveFramesPerHz: Float(f), crtRasterPos: t.rasterPos,
                                    crtHzCounter: Float(t.hzCounter % 4096))
            let rp = MTLRenderPassDescriptor()
            rp.colorAttachments[0].texture = target
            rp.colorAttachments[0].loadAction = .clear
            rp.colorAttachments[0].storeAction = .store
            let enc = try XCTUnwrap(cb.makeRenderCommandEncoder(descriptor: rp))
            enc.setRenderPipelineState(pipeline)
            enc.setVertexBuffer(vbuf, offset: 0, index: 0)
            enc.setVertexBytes(&uniforms, length: MemoryLayout<ShaderUniforms>.size, index: 1)
            enc.setFragmentBytes(&uniforms, length: MemoryLayout<ShaderUniforms>.size, index: 0)
            enc.setFragmentBytes(&params, length: MemoryLayout<BeamParams>.size, index: 1)
            enc.setFragmentTextures(ring.textures, range: 0..<3)
            enc.setFragmentSamplerState(sampler, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            enc.endEncoding()
            cb.commit(); cb.waitUntilCompleted()
            rowsPerRefresh.append(rowLevels(target))
        }

        // Print: one line per panel refresh, one character per 2 rows (top → bottom).
        let ramp = Array(" .:-=+*#%@")
        for (n, rows) in rowsPerRefresh.enumerated() {
            let t = BeamSim.timing(frame: UInt64(n), effectiveFramesPerHz: f)
            let line = stride(from: 0, to: size, by: 2).map { ramp[min(9, Int(rows[$0] * 9.99))] }
            print("[BeamSim] refresh \(n) hz \(t.hzCounter) raster \(String(format: "%.3f", t.rasterPos)) |\(String(line))|")
        }

        // Refreshes 4 and 5 carry tube Hz 1's picture, the bar at rows 8-15 (the slew gives tube
        // Hz 0 three refreshes, so Hz 1 is shown from refresh 4: one refresh of latency, as in
        // ShaderBeam with anti-retention on).
        let lin = { (v: Float) in v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.2) }
        for row in 8..<16 {
            XCTAssertGreaterThan(rowsPerRefresh[4][row], 0.5, "row \(row) lit as the beam passes")
            // White's light budget is gain 0.5 x 2 refreshes = one full refresh, split by scan position.
            XCTAssertEqual(lin(rowsPerRefresh[4][row]) + lin(rowsPerRefresh[5][row]), 1, accuracy: 0.06, "row \(row)")
        }
        // Where the bar was a tube refresh earlier is dark: no smear, which is the point.
        for row in 0..<8 { XCTAssertLessThan(rowsPerRefresh[4][row], 0.02, "row \(row)") }
        // Nothing ever lights where the picture is black.
        for rows in rowsPerRefresh { XCTAssertEqual(rows[40..<64].max() ?? 1, 0, accuracy: 0.01) }
    }

    // MARK: - Helpers

    private func makeTexture(_ device: MTLDevice, _ w: Int, _ h: Int, usage: MTLTextureUsage = [.shaderRead]) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = usage
        d.storageMode = .shared
        return device.makeTexture(descriptor: d)
    }

    private func fillBar(_ tex: MTLTexture, top: Int, height: Int) {
        var px = [UInt8](repeating: 0, count: tex.width * tex.height * 4)
        for y in 0..<tex.height {
            let on: UInt8 = (y >= top && y < top + height) ? 255 : 0
            for x in 0..<tex.width { let i = (y * tex.width + x) * 4; px[i] = on; px[i + 1] = on; px[i + 2] = on; px[i + 3] = 255 }
        }
        tex.replace(region: MTLRegionMake2D(0, 0, tex.width, tex.height), mipmapLevel: 0, withBytes: px, bytesPerRow: tex.width * 4)
    }

    /// Mean green level (0..1) of each row.
    private func rowLevels(_ tex: MTLTexture) -> [Float] {
        var px = [UInt8](repeating: 0, count: tex.width * tex.height * 4)
        tex.getBytes(&px, bytesPerRow: tex.width * 4, from: MTLRegionMake2D(0, 0, tex.width, tex.height), mipmapLevel: 0)
        return (0..<tex.height).map { y in
            Float((0..<tex.width).reduce(0) { $0 + Int(px[(y * tex.width + $1) * 4 + 1]) }) / Float(tex.width * 255)
        }
    }
}
