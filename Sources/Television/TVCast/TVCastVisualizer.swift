import AVFoundation
import OpenGL.GL3

/// MilkDrop pictures for a radio station (Lastenheft 67, 6): projectM, loaded at run time,
/// draws into an offscreen OpenGL context; the picture lands flipped upright in an IOSurface
/// pixel buffer that Metal reads without a copy, so the RetroMac shader comes after it.
/// It hears only the PCM the station plays out, never the microphone or the Mac's sound.
///
/// Three start profiles of RetroMac's own (section 4: Phosphor, Liquid Chrome, Tunnel 99),
/// changed with a 2-second blend; projectM's beat-driven hard cuts are off, so no white flashes.
///
/// shortcut: 800 × 450 and a full glFinish per picture; the product needs the measurements of
/// section 10.6, a quieter profile for reduced motion and a check of the performance reserve.
final class TVCastVisualizer {
    static let width = 800, height = 450

    private typealias Create = @convention(c) () -> OpaquePointer?
    private typealias Size = @convention(c) (OpaquePointer, Int, Int) -> Void
    private typealias Preset = @convention(c) (OpaquePointer, UnsafePointer<CChar>, Bool) -> Void
    private typealias PCM = @convention(c) (OpaquePointer, UnsafePointer<Float>, UInt32, UInt32) -> Void
    private typealias Render = @convention(c) (OpaquePointer) -> Void
    private typealias FPS = @convention(c) (OpaquePointer, Int32) -> Void
    private typealias Seconds = @convention(c) (OpaquePointer, Double) -> Void
    private typealias Flag = @convention(c) (OpaquePointer, Bool) -> Void

    private let pm: OpaquePointer
    private let pcmAdd: PCM, renderFrame: Render, destroy: Render, loadPreset: Preset
    private(set) var profile = 0
    private let context: CGLContextObj
    private var drawFBO: GLuint = 0, drawTexture: GLuint = 0, surfaceFBO: GLuint = 0, surfaceTexture: GLuint = 0
    let pixels: CVPixelBuffer

    init?(library: String, log: (String) -> Void) {
        guard let lib = dlopen(library, RTLD_NOW) else { log("projectM: \(String(cString: dlerror()))"); return nil }
        func sym<T>(_ name: String, _: T.Type) -> T? { dlsym(lib, name).map { unsafeBitCast($0, to: T.self) } }
        guard let create = sym("projectm_create", Create.self), let size = sym("projectm_set_window_size", Size.self),
              let preset = sym("projectm_load_preset_data", Preset.self), let pcm = sym("projectm_pcm_add_float", PCM.self),
              let render = sym("projectm_opengl_render_frame", Render.self), let fps = sym("projectm_set_fps", FPS.self),
              let destroy = sym("projectm_destroy", Render.self), let soft = sym("projectm_set_soft_cut_duration", Seconds.self),
              let hard = sym("projectm_set_hard_cut_enabled", Flag.self)
        else { log("projectM: symbols missing"); return nil }

        let attrs: [CGLPixelFormatAttribute] = [kCGLPFAOpenGLProfile, CGLPixelFormatAttribute(UInt32(kCGLOGLPVersion_GL4_Core.rawValue)),
                                                kCGLPFAAccelerated, kCGLPFAAllowOfflineRenderers, CGLPixelFormatAttribute(0)]
        var format: CGLPixelFormatObj?, count: GLint = 0, ctx: CGLContextObj?
        guard CGLChoosePixelFormat(attrs, &format, &count) == kCGLNoError, let format,
              CGLCreateContext(format, nil, &ctx) == kCGLNoError, let ctx else { log("projectM: no OpenGL context"); return nil }
        CGLDestroyPixelFormat(format)
        context = ctx

        var pb: CVPixelBuffer?
        let pbAttrs: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [:], kCVPixelBufferMetalCompatibilityKey as String: true,
                                      kCVPixelBufferOpenGLCompatibilityKey as String: true]
        guard CVPixelBufferCreate(nil, Self.width, Self.height, kCVPixelFormatType_32BGRA, pbAttrs as CFDictionary, &pb) == kCVReturnSuccess,
              let pb, let surface = CVPixelBufferGetIOSurface(pb)?.takeUnretainedValue() else { log("projectM: no surface"); return nil }
        pixels = pb

        CGLSetCurrentContext(ctx)
        let w = GLsizei(Self.width), h = GLsizei(Self.height)
        // projectM draws into a plain texture; a flipped blit then puts it into the shared surface.
        glGenTextures(1, &drawTexture)
        glBindTexture(GLenum(GL_TEXTURE_2D), drawTexture)
        glTexImage2D(GLenum(GL_TEXTURE_2D), 0, GL_RGBA8, w, h, 0, GLenum(GL_RGBA), GLenum(GL_UNSIGNED_BYTE), nil)
        glGenFramebuffers(1, &drawFBO)
        glBindFramebuffer(GLenum(GL_FRAMEBUFFER), drawFBO)
        glFramebufferTexture2D(GLenum(GL_FRAMEBUFFER), GLenum(GL_COLOR_ATTACHMENT0), GLenum(GL_TEXTURE_2D), drawTexture, 0)
        glGenTextures(1, &surfaceTexture)
        glBindTexture(GLenum(GL_TEXTURE_RECTANGLE), surfaceTexture)
        guard CGLTexImageIOSurface2D(ctx, GLenum(GL_TEXTURE_RECTANGLE), GLenum(GL_RGBA), w, h, GLenum(GL_BGRA),
                                     GLenum(GL_UNSIGNED_INT_8_8_8_8_REV), surface, 0) == kCGLNoError else { log("projectM: surface not shared"); return nil }
        glGenFramebuffers(1, &surfaceFBO)
        glBindFramebuffer(GLenum(GL_FRAMEBUFFER), surfaceFBO)
        glFramebufferTexture2D(GLenum(GL_FRAMEBUFFER), GLenum(GL_COLOR_ATTACHMENT0), GLenum(GL_TEXTURE_RECTANGLE), surfaceTexture, 0)
        guard glCheckFramebufferStatus(GLenum(GL_FRAMEBUFFER)) == GLenum(GL_FRAMEBUFFER_COMPLETE) else { log("projectM: framebuffer incomplete"); return nil }

        glBindFramebuffer(GLenum(GL_FRAMEBUFFER), drawFBO)
        guard let handle = create() else { log("projectM: create failed"); return nil }
        pm = handle
        size(handle, Self.width, Self.height)
        fps(handle, Int32(TVCastEngine.fps))
        soft(handle, 2)
        hard(handle, false)
        Self.profiles[0].preset.withCString { preset(handle, $0, false) }
        loadPreset = preset
        pcmAdd = pcm
        renderFrame = render
        self.destroy = destroy
        CGLSetCurrentContext(nil)
    }

    deinit {
        CGLSetCurrentContext(context)
        destroy(pm)
        glDeleteFramebuffers(1, &drawFBO); glDeleteFramebuffers(1, &surfaceFBO)
        glDeleteTextures(1, &drawTexture); glDeleteTextures(1, &surfaceTexture)
        CGLSetCurrentContext(nil)
        CGLDestroyContext(context)
    }

    /// Another start profile, blended in over two seconds; the music and its analysis go on.
    func show(_ i: Int) {
        profile = (i % Self.profiles.count + Self.profiles.count) % Self.profiles.count
        CGLSetCurrentContext(context)
        Self.profiles[profile].preset.withCString { loadPreset(pm, $0, true) }
        CGLSetCurrentContext(nil)
    }

    /// The station's sound as it is played out.
    func add(_ pcm: AVAudioPCMBuffer) {
        let n = Int(pcm.frameLength)
        guard n > 0, let ch = pcm.floatChannelData else { return }
        var mixed = [Float](repeating: 0, count: n * 2)
        for i in 0..<n { mixed[2 * i] = ch[0][i]; mixed[2 * i + 1] = ch[1][i] }
        pcmAdd(pm, mixed, UInt32(n), 2)
    }

    /// One picture into `pixels`, finished before Metal reads it.
    func render() {
        CGLSetCurrentContext(context)
        let w = GLint(Self.width), h = GLint(Self.height)
        glBindFramebuffer(GLenum(GL_FRAMEBUFFER), drawFBO)
        renderFrame(pm)
        glBindFramebuffer(GLenum(GL_READ_FRAMEBUFFER), drawFBO)
        glBindFramebuffer(GLenum(GL_DRAW_FRAMEBUFFER), surfaceFBO)
        glBlitFramebuffer(0, 0, w, h, 0, h, w, 0, GLbitfield(GL_COLOR_BUFFER_BIT), GLenum(GL_NEAREST))
        glFinish()
        CGLSetCurrentContext(nil)
    }

    /// RetroMac's own presets, so none of a third party needs clearing. Phosphor: mint traces of
    /// the waveform as on an oscilloscope, a short afterglow, the bass barely breathing. Liquid
    /// Chrome: a mirrored waveform melting in violet and blue, the mids warping it. Tunnel 99:
    /// rings of the waveform flying outwards, the bass speeding them, the colours turning.
    static let profiles: [(name: String, preset: String)] = [("Phosphor", """
    [preset00]
    fGammaAdj=1.2
    fDecay=0.85
    fVideoEchoAlpha=0
    nWaveMode=6
    bAdditiveWaves=0
    bWaveThick=1
    bMaximizeWaveColor=0
    bTexWrap=0
    fWaveAlpha=0.75
    fWaveScale=1.4
    fWaveSmoothing=0.5
    zoom=1
    rot=0
    warp=0
    cx=0.5
    cy=0.5
    dx=0
    dy=0
    sx=1
    sy=1
    wave_r=0.25
    wave_g=0.95
    wave_b=0.65
    wave_x=0.5
    wave_y=0.5
    ob_size=0
    ib_size=0
    per_frame_1=wave_y = 0.5 + 0.02*sin(time*0.5);
    per_frame_2=decay = 0.86 + 0.04*min(treb_att, 1);
    per_frame_3=zoom = 1 + 0.004*min(bass_att, 2);
    per_frame_4=wave_r = 0.25; wave_g = 0.9 + 0.08*sin(time*0.7); wave_b = 0.65;
    """), ("Liquid Chrome", """
    [preset00]
    fGammaAdj=1.4
    fDecay=0.98
    fVideoEchoZoom=1.01
    fVideoEchoAlpha=0.5
    nVideoEchoOrientation=1
    nWaveMode=2
    bAdditiveWaves=1
    bWaveThick=1
    bMaximizeWaveColor=0
    bTexWrap=1
    bDarkenCenter=1
    fWaveAlpha=0.8
    fWaveScale=0.9
    fWaveSmoothing=0.8
    fWarpAnimSpeed=0.8
    fWarpScale=1.8
    zoom=1.005
    rot=0
    warp=0.5
    cx=0.5
    cy=0.5
    dx=0
    dy=0
    sx=1
    sy=1
    wave_r=0.6
    wave_g=0.3
    wave_b=1
    wave_x=0.5
    wave_y=0.5
    ob_size=0
    ib_size=0
    per_frame_1=wave_r = 0.45 + 0.2*sin(time*0.31);
    per_frame_2=wave_g = 0.3 + 0.15*sin(time*0.23 + 1.7);
    per_frame_3=wave_b = 0.95;
    per_frame_4=warp = 0.3 + 0.4*min(mid_att, 2);
    per_frame_5=zoom = 1.0 + 0.02*min(bass_att, 2);
    per_frame_6=rot = 0.008*sin(time*0.2);
    """), ("Tunnel 99", """
    [preset00]
    fGammaAdj=1.5
    fDecay=0.97
    fVideoEchoAlpha=0
    nWaveMode=0
    bAdditiveWaves=1
    bWaveThick=1
    bMaximizeWaveColor=1
    bTexWrap=0
    bDarkenCenter=1
    fWaveAlpha=0.9
    fWaveScale=0.6
    fWaveSmoothing=0.6
    zoom=1.05
    rot=0
    warp=0.05
    cx=0.5
    cy=0.5
    dx=0
    dy=0
    sx=1
    sy=1
    wave_r=1
    wave_g=0.5
    wave_b=0.2
    wave_x=0.5
    wave_y=0.5
    ob_size=0
    ib_size=0
    per_frame_1=zoom = 1.03 + 0.05*min(bass_att, 2);
    per_frame_2=wave_r = 0.5 + 0.5*sin(time*1.3);
    per_frame_3=wave_g = 0.5 + 0.5*sin(time*1.7 + 2);
    per_frame_4=wave_b = 0.5 + 0.5*sin(time*1.1 + 4);
    per_frame_5=rot = 0.02*sin(time*0.3);
    per_frame_6=cx = 0.5 + 0.04*sin(time*0.4);
    per_frame_7=cy = 0.5 + 0.04*cos(time*0.33);
    """)]
}
