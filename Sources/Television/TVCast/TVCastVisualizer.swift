import AVFoundation
import OpenGL.GL3

/// MilkDrop pictures for a radio station (Lastenheft 67, 6): projectM, loaded at run time,
/// draws into an offscreen OpenGL context; the picture lands flipped upright in an IOSurface
/// pixel buffer that Metal reads without a copy, so the RetroMac shader comes after it.
/// It hears only the PCM the station plays out, never the microphone or the Mac's sound.
///
/// shortcut: one built-in preset, 800 × 450 and a full glFinish per picture; the product needs
/// preset choice, transitions and the measurements of section 10.6.
final class TVCastVisualizer {
    static let width = 800, height = 450

    private typealias Create = @convention(c) () -> OpaquePointer?
    private typealias Size = @convention(c) (OpaquePointer, Int, Int) -> Void
    private typealias Preset = @convention(c) (OpaquePointer, UnsafePointer<CChar>, Bool) -> Void
    private typealias PCM = @convention(c) (OpaquePointer, UnsafePointer<Float>, UInt32, UInt32) -> Void
    private typealias Render = @convention(c) (OpaquePointer) -> Void
    private typealias FPS = @convention(c) (OpaquePointer, Int32) -> Void

    private let pm: OpaquePointer
    private let pcmAdd: PCM, renderFrame: Render, destroy: Render
    private let context: CGLContextObj
    private var drawFBO: GLuint = 0, drawTexture: GLuint = 0, surfaceFBO: GLuint = 0, surfaceTexture: GLuint = 0
    let pixels: CVPixelBuffer

    init?(library: String, log: (String) -> Void) {
        guard let lib = dlopen(library, RTLD_NOW) else { log("projectM: \(String(cString: dlerror()))"); return nil }
        func sym<T>(_ name: String, _: T.Type) -> T? { dlsym(lib, name).map { unsafeBitCast($0, to: T.self) } }
        guard let create = sym("projectm_create", Create.self), let size = sym("projectm_set_window_size", Size.self),
              let preset = sym("projectm_load_preset_data", Preset.self), let pcm = sym("projectm_pcm_add_float", PCM.self),
              let render = sym("projectm_opengl_render_frame", Render.self), let fps = sym("projectm_set_fps", FPS.self),
              let destroy = sym("projectm_destroy", Render.self)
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
        Self.preset.withCString { preset(handle, $0, false) }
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

    /// RetroMac's own preset, so no third-party preset needs clearing: a ring of the waveform
    /// that the bass zooms and the mids warp, the highs turning it, colours drifting slowly,
    /// a long afterglow and no white flashes.
    static let preset = """
    [preset00]
    fRating=3
    fGammaAdj=1.6
    fDecay=0.955
    fVideoEchoZoom=1
    fVideoEchoAlpha=0
    nVideoEchoOrientation=0
    nWaveMode=0
    bAdditiveWaves=1
    bWaveDots=0
    bWaveThick=1
    bMaximizeWaveColor=1
    bTexWrap=1
    bDarkenCenter=1
    fWaveAlpha=0.85
    fWaveScale=1.1
    fWaveSmoothing=0.7
    fWarpAnimSpeed=1
    fWarpScale=1.4
    fZoomExponent=1
    zoom=1.01
    rot=0
    cx=0.5
    cy=0.5
    dx=0
    dy=0
    warp=0.2
    sx=1
    sy=1
    wave_r=0.4
    wave_g=0.8
    wave_b=1
    wave_x=0.5
    wave_y=0.5
    ob_size=0
    ib_size=0
    per_frame_1=wave_r = 0.5 + 0.45*sin(time*0.37);
    per_frame_2=wave_g = 0.5 + 0.45*sin(time*0.29 + 2.1);
    per_frame_3=wave_b = 0.5 + 0.45*sin(time*0.23 + 4.2);
    per_frame_4=zoom = 0.99 + 0.05*min(bass_att, 2);
    per_frame_5=rot = 0.015*(treb_att - 1);
    per_frame_6=warp = 0.1 + 0.25*min(mid_att, 2);
    per_frame_7=decay = 0.955 - 0.01*min(bass_att, 1.5);
    """
}
