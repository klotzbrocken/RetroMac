import Metal

/// The colour depth of Windows 95's simulated graphics card on the whole screen (Maik,
/// 2026-12-13): 16 colours dithered, 256 colours from the current hardware palette, or High
/// Color's 5-6-5. Applied to the captured signal ahead of the shader, like the phosphor's
/// afterglow, so a CRT preset shows a 256-colour picture rather than 256-colour scanlines.
enum ScreenColors {
    enum Mode: Equatable { case off, palette([UInt32], dither: Bool), highColor }

    /// What the renderers draw with; they pick it up at their next frame.
    private(set) static var mode: Mode = .off
    /// The nearest-colour table for `mode`'s palette.
    private(set) static var table: [UInt8] = []
    /// Goes up with every change, so a still screen is drawn again in its new colours.
    private(set) static var version = 0
    /// What was asked for last, before its table is ready.
    private(set) static var wanted: Mode = .off

    /// On the main thread. A palette's table is worked out off it first (a quarter of a second).
    static func set(_ new: Mode) {
        guard new != wanted else { return }
        wanted = new
        guard case .palette(let palette, _) = new else { mode = new; version &+= 1; return }
        DispatchQueue.global(qos: .userInitiated).async {
            let t = lut(palette)
            DispatchQueue.main.async {
                guard wanted == new else { return }   // a newer one is on its way
                mode = new; table = t; version &+= 1
            }
        }
    }

    static let vga16: [UInt32] = [0x000000, 0x800000, 0x008000, 0x808000, 0x000080, 0x800080, 0x008080, 0xC0C0C0,
                                  0x808080, 0xFF0000, 0x00FF00, 0xFFFF00, 0x0000FF, 0xFF00FF, 0x00FFFF, 0xFFFFFF]
    /// What Windows gives a screen whose programs bring no palette: its fixed colours and the 6×6×6
    /// halftone cube. Without the four special ones (money green, sky blue, cream, medium grey):
    /// nearest to them, every light grey of macOS turned cream.
    static let halftone: [UInt32] = Win95Palette.system.map(\.rgb).filter { ![0xC0DCC0, 0xA6CAF0, 0xFFFBF0, 0xA0A0A4].contains($0) } + (0..<216).map { (i: Int) -> UInt32 in
        let r = UInt32(i / 36 * 51), g = UInt32(i / 6 % 6 * 51), b = UInt32(i % 6 * 51)
        return r << 16 | g << 8 | b
    }

    static let size = 32
    /// For each of 32³ cells the nearest colour of `palette`, RGBA8 for a 3D texture.
    static func lut(_ palette: [UInt32]) -> [UInt8] {
        let n = size, cols = palette.map { (Int($0 >> 16 & 255), Int($0 >> 8 & 255), Int($0 & 255)) }
        var out = [UInt8](repeating: 255, count: n * n * n * 4)
        for b in 0..<n { for g in 0..<n { for r in 0..<n {
            let cr = (r * 255 + 15) / (n - 1), cg = (g * 255 + 15) / (n - 1), cb = (b * 255 + 15) / (n - 1)
            var best = cols[0], bestD = Int.max
            for p in cols {
                let dr = p.0 - cr, dg = p.1 - cg, db = p.2 - cb
                let d: Int = dr * dr * 3 + dg * dg * 4 + db * db * 2
                if d < bestD { bestD = d; best = p }
            }
            let i = ((b * n + g) * n + r) * 4
            out[i] = UInt8(best.0); out[i + 1] = UInt8(best.1); out[i + 2] = UInt8(best.2)
        } } }
        return out
    }
}

/// The pass itself, one per renderer.
final class ScreenColorsPass {
    private let device: MTLDevice
    private let pipeline: MTLComputePipelineState
    private var lutTexture: MTLTexture?
    private var target: MTLTexture?
    private var builtVersion = -1
    private struct Params { var mode: Int32; var dither: Float; var n: Float }

    init(device: MTLDevice) throws {
        self.device = device
        let source = """
        #include <metal_stdlib>
        using namespace metal;
        struct Params { int mode; float dither; float n; };
        constant float bayer[16] = { 0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5 };
        kernel void colors(texture2d<float, access::read> src [[texture(0)]], texture2d<float, access::write> dst [[texture(1)]],
                           texture3d<float, access::read> lut [[texture(2)]], constant Params& p [[buffer(0)]],
                           uint2 gid [[thread_position_in_grid]]) {
            if (gid.x >= dst.get_width() || gid.y >= dst.get_height()) return;
            float4 c = src.read(gid);
            if (p.mode == 2) {                                   // High Color: 5-6-5
                c.rgb = float3(round(c.r * 31.0) / 31.0, round(c.g * 63.0) / 63.0, round(c.b * 31.0) / 31.0);
            } else {
                float d = (bayer[(gid.y % 4) * 4 + gid.x % 4] + 0.5) / 16.0 - 0.5;
                float3 v = clamp(c.rgb + d * p.dither, 0.0, 1.0);
                uint3 cell = uint3(round(v * (p.n - 1.0)));
                c.rgb = lut.read(cell).rgb;
            }
            dst.write(c, gid);
        }
        """
        let library = try device.makeLibrary(source: source, options: nil)
        pipeline = try device.makeComputePipelineState(function: library.makeFunction(name: "colors")!)
    }

    /// The signal in the simulated card's colours, or `source` when the mode is off.
    func apply(source: MTLTexture, commandBuffer: MTLCommandBuffer) -> MTLTexture {
        let mode = ScreenColors.mode
        guard mode != .off, source.pixelFormat == .bgra8Unorm else { return source }
        var dither: Float = 0
        if builtVersion != ScreenColors.version {
            builtVersion = ScreenColors.version
            if case .palette = mode { lutTexture = makeLUT(ScreenColors.table) }
        }
        if lutTexture == nil { lutTexture = makeLUT([UInt8](repeating: 0, count: ScreenColors.size * ScreenColors.size * ScreenColors.size * 4)) }
        if case .palette(_, let d) = mode { dither = d ? 0.5 : 0 }
        if target?.width != source.width || target?.height != source.height {
            let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: source.width, height: source.height, mipmapped: false)
            desc.usage = [.shaderRead, .shaderWrite]
            desc.storageMode = .private
            target = device.makeTexture(descriptor: desc)
        }
        guard let target, let lut = lutTexture, let encoder = commandBuffer.makeComputeCommandEncoder() else { return source }
        var params = Params(mode: mode == .highColor ? 2 : 1, dither: dither, n: Float(ScreenColors.size))
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(source, index: 0)
        encoder.setTexture(target, index: 1)
        encoder.setTexture(lut, index: 2)
        encoder.setBytes(&params, length: MemoryLayout<Params>.size, index: 0)
        let w = pipeline.threadExecutionWidth, h = pipeline.maxTotalThreadsPerThreadgroup / w
        encoder.dispatchThreads(MTLSize(width: source.width, height: source.height, depth: 1),
                                threadsPerThreadgroup: MTLSize(width: w, height: h, depth: 1))
        encoder.endEncoding()
        return target
    }

    private func makeLUT(_ bytes: [UInt8]) -> MTLTexture? {
        let n = ScreenColors.size
        let desc = MTLTextureDescriptor()
        desc.textureType = .type3D; desc.pixelFormat = .rgba8Unorm
        desc.width = n; desc.height = n; desc.depth = n
        desc.usage = .shaderRead
        guard let t = device.makeTexture(descriptor: desc) else { return nil }
        bytes.withUnsafeBytes { t.replace(region: MTLRegionMake3D(0, 0, 0, n, n, n), mipmapLevel: 0, slice: 0,
                                          withBytes: $0.baseAddress!, bytesPerRow: n * 4, bytesPerImage: n * n * 4) }
        return t
    }
}
