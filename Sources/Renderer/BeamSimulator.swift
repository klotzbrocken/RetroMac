import AppKit
import Metal

/// Host side of the CRT Beam Simulator (`crt-beam-sim`, shader in `BeamSimShader.swift`): when
/// it may run, where the simulated beam is on a given panel refresh, and the ring of the last
/// three tube refreshes' pictures. The timing follows ShaderBeam's `CRTBeamSimulatorShader.h`.
enum BeamSim {
    static let presetID = "crt-beam-sim"
    /// The simulated tube's refresh rate, and the rate its picture is captured at: an NTSC-rate
    /// tube from 120 Hz panels up, a PAL-rate one at 50 Hz on 100–119 Hz panels, so a 100 Hz
    /// monitor scans two refreshes per tube picture as well.
    static func crtHz(forRefresh fps: Int) -> Int { fps >= 120 ? 60 : 50 }
    /// What runs instead where the simulator cannot.
    static let fallbackPreset = "crt-lite"

    /// A rolling scan needs at least two panel refreshes per tube refresh: at 60 Hz there is one,
    /// and the "scan" would be the whole picture blinking at 30 Hz.
    static func isAvailable(maximumFramesPerSecond fps: Int) -> Bool { fps >= 2 * crtHz(forRefresh: fps) }

    /// Whether the screen the effect would run on can carry it: the chosen display, or any screen
    /// when the effect covers all of them (a 60 Hz one among them shows its picture unchanged).
    static var isAvailableOnTarget: Bool {
        let id = AppSettings.shared.targetDisplayID
        let chosen = NSScreen.screens.filter { $0.displayID == id }
        let screens = id == 0 || chosen.isEmpty ? NSScreen.screens : chosen
        return isAvailable(maximumFramesPerSecond: screens.map(\.maximumFramesPerSecond).max() ?? 60)
    }

    /// Panel refreshes per tube refresh for a view asked to draw at `refresh` and measured
    /// drawing at `measuredRate`. 1 means "show the picture unchanged": Low Power Mode holds
    /// ProMotion at 60 Hz while the screen still reports 120, and a beam timed for 120 would then
    /// flash at 30 Hz.
    static func framesPerHz(refresh: Int, measuredRate: Double) -> Double {
        guard isAvailable(maximumFramesPerSecond: refresh), measuredRate >= 0.75 * Double(refresh) else { return 1 }
        return Double(refresh) / Double(crtHz(forRefresh: refresh))
    }

    /// ShaderBeam's LCD anti-retention: with an even whole number of refreshes per Hz every pixel
    /// is lit on refreshes of the same polarity, and an LCD's inversion drive builds up a charge
    /// that shows as image retention. A 0.001 slew walks the phase across both polarities (one
    /// skipped refresh every ~17 s at 120 Hz). Mac panels with ProMotion are LCDs.
    static func effectiveFramesPerHz(_ framesPerHz: Double) -> Double {
        framesPerHz.rounded() == framesPerHz && Int(framesPerHz) % 2 == 0 ? framesPerHz + 0.001 : framesPerHz
    }

    /// Where the beam is on panel refresh number `frame`: its position down the tube (0..1) and
    /// the number of the tube refresh it belongs to. Doubles, as in ShaderBeam, because floats
    /// round inconsistently on some frame numbers.
    static func timing(frame: UInt64, effectiveFramesPerHz f: Double) -> (rasterPos: Float, hzCounter: UInt64) {
        let n = Double(frame)
        return (Float(fmod(n, f) / f), UInt64(floor(n / f)))
    }
}

/// Mirrors `BeamParams` in the shader (buffer 1).
struct BeamParams {
    var gamma: Float = 2.2        // ShaderBeam's defaults
    var gainVsBlur: Float = 0.5
    var effectiveFramesPerHz: Float
    var crtRasterPos: Float = 0
    /// Only differences reach the result, so it is wrapped to stay exact in a float.
    var crtHzCounter: Float = 0

    /// Draws the current picture unchanged (the shader's fewer-than-two-refreshes branch).
    static let passThrough = BeamParams(effectiveFramesPerHz: 1)
}

/// The pictures of the last three tube refreshes, newest first. Copies, so no capture surface is
/// held past the frame that delivered it.
final class BeamFrameRing {
    private(set) var textures: [MTLTexture]
    /// The tube refresh the newest picture belongs to; nil until the first push.
    private(set) var hzCounter: UInt64?

    init?(device: MTLDevice, like source: MTLTexture) {
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: source.pixelFormat, width: source.width,
                                                            height: source.height, mipmapped: false)
        desc.usage = .shaderRead
        desc.storageMode = .private
        let made = (0..<3).compactMap { _ in device.makeTexture(descriptor: desc) }
        guard made.count == 3 else { return nil }
        textures = made
    }

    func matches(_ source: MTLTexture) -> Bool {
        textures[0].width == source.width && textures[0].height == source.height
            && textures[0].pixelFormat == source.pixelFormat
    }

    /// A new tube refresh begins with `source`: everything ages by one and the oldest texture is
    /// reused for the new picture. The first push fills all three, so the fade never reaches
    /// into undefined memory.
    func push(_ source: MTLTexture, hz: UInt64, commandBuffer: MTLCommandBuffer) {
        let first = hzCounter == nil
        textures = [textures[2], textures[0], textures[1]]
        hzCounter = hz
        guard let blit = commandBuffer.makeBlitCommandEncoder() else { return }
        for target in first ? textures : [textures[0]] {
            blit.copy(from: source, to: target)
        }
        blit.endEncoding()
    }
}
