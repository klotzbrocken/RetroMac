import Foundation

enum BuiltinShaders {
    static func source(for name: String) throws -> String {
        guard let src = shaders[name] else {
            throw ShaderError.notFound(name)
        }
        return header + src
    }

    enum ShaderError: Error {
        case notFound(String)
    }

    private static let header = """
    #include <metal_stdlib>
    using namespace metal;

    struct VertexIn {
        float2 position [[attribute(0)]];
        float2 texCoord [[attribute(1)]];
    };

    struct VertexOut {
        float4 position [[position]];
        float2 texCoord;
    };

    struct Uniforms {
        float4x4 mvp;
        float4 outputSize;
        float4 sourceSize;
        float4 originalSize;
        float4 finalViewportSize;
        uint frameCount;
        int frameDirection;
        float intensity;
        float vignetteIntensity;
        float layout;
    };

    float3 applyVignette(float3 color, float2 uv, float vignetteIntensity) {
        if (vignetteIntensity <= 0.001) return color;
        float2 v = uv * (1.0 - uv);
        float vig = v.x * v.y * 15.0;
        float amount = pow(vig, vignetteIntensity * 0.5);
        return color * amount;
    }

    float sampleSourceAlpha(texture2d<float> source, sampler s, float2 uv) {
        return source.sample(s, uv).a;
    }

    // Smooth aperture-grille / phosphor-triad mask. Real CRTs have NO sharp pixel borders
    // regardless of the mask type — hard if/else RGB stripes read as TFT subpixels ("fly
    // screen"). Each channel's brightness instead varies as a soft cosine across the triad,
    // so it reads as glowing phosphors. `sub` is the horizontal position in SUBPIXELS (3 per
    // RGB triad); `strength` (0..1) blends from no mask to full mask.
    float3 crtPhosphorMask(float sub, float strength) {
        float a = sub * 2.09439510239;                          // 2*pi/3 per subpixel
        float3 phase = float3(0.0, 2.09439510239, 4.18879020479); // 0/120/240 degrees
        float3 m = 0.6 + 0.4 * cos(a - phase);                  // soft lobes, never fully black
        return mix(float3(1.0), m, clamp(strength, 0.0, 1.0));
    }

    struct VertexData {
        packed_float2 position;
        packed_float2 texCoord;
    };

    vertex VertexOut vertex_main(
        uint vid [[vertex_id]],
        const device VertexData* vertices [[buffer(0)]],
        constant Uniforms& uniforms [[buffer(1)]]
    ) {
        VertexOut out;
        out.position = float4(vertices[vid].position, 0.0, 1.0);
        out.texCoord = vertices[vid].texCoord;
        return out;
    }

    """

    /// Every id with a compiled shader behind it. Exists so a test can hold this list and the
    /// picker's list against each other: they are maintained by hand, and a name in one and not
    /// the other is either invisible or silently falls back to another preset.
    static var allPresetIDs: [String] { Array(shaders.keys) }

    private static let shaders: [String: String] = [
        "zfast-crt": zfastCRTShader,
        "crt-lottes": crtLottesShader,
        "crt-geom": crtGeomShader,
        "vhs": vhsShader,
        "s-vhs": sVhsShader,
        "ntsc": ntscShader,
        "nlo-vhs-sp": nloVhsSpShader,
        "crt-easymode": crtEasymodeShader,
        "crt-beam-sim": BeamSimShader.source,   // needs the frame ring RetroRenderer binds for it
        "pal": palShader,
        // The era shaders: one look per epoch, meant to be left switched on all day.
        //
        // They carry NO raster, and that is a decision backed by measurement rather than taste.
        // On a 1x 1080p panel a raster needs three screen pixels to be resolved at all, and
        // three screen pixels is also the stroke width of the text on the desktop. Three routes
        // were built and measured: no raster at all reads as a grey filter; a uniform raster at
        // three pixels measured 26% row modulation on a live frame, which is a venetian blind
        // over the whole screen; and a detail-gated raster leaves a measured 3 to 8 percent
        // bright halo around every piece of text, which reads as haze. The raster and the
        // content are competing for the same pixels and no strength setting resolves that.
        //
        // So the structure moved to where nobody reads: it is baked into the wallpaper at
        // device-pixel resolution by WallpaperRaster, behind every window. What is left here is
        // the tone of the era — white point, black level, the way bright things spill — applied
        // to the whole screen at a strength that costs nothing to work in.
        "crt-readable": crtReadable(3, 0.0),
        "lcd-tft": lcdTFT(3, 0.0),
        "lcd-grid": lcdGridShader,
        "lcd3x": lcd3xShader,
        "zfast-lcd": zfastLcdShader,
        "gameboy": gameboyShader,
        // Single-colour screens from documented colours (BURNIN's sources): a picture made of its
        // own brightness, so text stays as sharp as it was.
        "orange-plasma": monoScreen(fg: (1.0, 0.416, 0.102), bg: (0.078, 0.020, 0.0), scanlines: false),   // IBM P70 #ff6a1a on #140500
        "white-phosphor": monoScreen(fg: (0.706, 0.847, 1.0), bg: (0.020, 0.027, 0.039), scanlines: true),  // DEC VT100 P4 #b4d8ff on #05070a
        "amber-monitor": amberMonitorShader,
        "green-phosphor": greenPhosphorShader,
        "crt-aperture": crtApertureShader,
        "sepia": sepiaShader,
        "crt-hyllian-glow": crtHyllianGlowShader,
        "ntsc-320px": ntsc320pxShader,
        "newpixie-crt": newpixieCrtShader,
        "pvm-2730qm": pvm2730Shader,
        "pvm-20l4": pvm20l4Shader,
        "bo-mx8000": boMx8000Shader,
        "crt-gdv-mini-ultra": crtGdvMiniUltraShader,
        "curvature-x": curvatureXShader,
        "newpixie": newpixieShader,
        "mini-ultra-trinitron": miniUltraTrinitronShader,
        "bw-film": bwFilmShader,
        "bw-noir": bwNoirShader,
        "mac-classic": macClassicShader,
        "apple-ii": appleIIShader,
        "aqua": aquaShader,
        "crt-royale-lite": crtRoyaleLiteShader,
        "trinitron-tv": trinitronTVShader,
        "vcr-tracking": vcrTrackingShader,
        "cinema-film": cinemaFilmShader,
        "late-night-crt": lateNightCrtShader,
        "newsroom-1987": newsroom1987Shader,
        "vhs-tape": vhsTapeShader,
        "terminal-green": terminalGreenShader,
        "crt-lite": crtLiteShader,
        "lcd-lite": lcdLiteShader,
        "lcd-retro-lite": lcdRetroLiteShader,
        "lcd-macbook": lcdMacBookShader,
        "mac-glass-lite": macGlassShader,
        "mac-glass-bw-lite": macGlassShader,
        "lcd-sharp-lite": lcdSharpLiteShader,
        "lcd-broken-lite": lcdBrokenLiteShader,
        "bw-lite": bwLiteShader,
        "amber-lite": amberLiteShader,
        "green-lite": amberLiteShader,   // the same tube; macOS's colour filter makes it green
        "vhs-lite": vhsLiteShader,
        "scanlines-lite": scanlinesLiteShader,
        "grain-lite": grainLiteShader,
        // Special Thx
        "joel-gdv-ntsc": joelGdvNtscShader,
        "retro-crisis-composite": retroCrisisCompositeShader,
        "retro-crisis-rgb": retroCrisisRGBShader,
        // Damage and a CRT look of our own (3.2).
        "crt-mattias-style": crtMattiasStyleShader,
        "water-damage": waterDamageShader,
        "lcd-broken": lcdBrokenShader,
        "crt-damage": crtDamageShader,
        "crt-damage-broken": crtBrokenShader,
        "crt-worn": crtWornShader,
        "lcd-pixel-errors": lcdPixelErrorsShader,
        "lcd-image-retention": lcdImageRetentionShader,
    ]

    // MARK: - CRT Mattias — RetroMac's own take on Mattias' Shadertoy CRT look
    //
    // Written from a list of what the look does, not from its code: the Shadertoy original
    // (lsB3DV) carries CC BY-NC-SA, which a paid GPL app cannot take. One pass, eleven taps.

    private static let crtMattiasStyleShader = """
    float cm_hash(float2 p) {
        uint2 q = uint2(int2(p));
        uint h = q.x * 1597334677u ^ q.y * 3812015801u;
        h = (h ^ (h >> 16)) * 0x7feb352du;
        h ^= h >> 15;
        return float(h) * (1.0 / 4294967295.0);
    }

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 outSize = uniforms.outputSize.xy;
        float intensity = uniforms.intensity;
        float time = float(uniforms.frameCount) / 60.0;
        float3 original = source.sample(s, uv).rgb;

        // Mild barrel: each axis bends with the square of the other, a touch of overscan.
        float2 c = (uv * 2.0 - 1.0) * 0.985;
        float2 cw = c * (1.0 + float2(0.045, 0.065) * c.yx * c.yx);
        float2 uc = cw * 0.5 + 0.5;
        float edge = max(abs(cw.x), abs(cw.y));
        float inside = 1.0 - smoothstep(0.996, 1.0, edge);

        // One "tube line" in output pixels: ~360 lines on any screen.
        float lineH = max(3.0, outSize.y / 360.0);
        float2 stp = lineH / outSize;

        // Channel-separated soft blur: each gun two bilinear taps half a line apart, offset
        // from the others so edges carry a faint red/blue fringe.
        float2 bx = float2(stp.x * 0.5, 0.0);
        float2 oR = float2( 0.35,  0.08) * stp;
        float2 oB = float2(-0.35, -0.08) * stp;
        float r = 0.5 * (source.sample(s, uc + oR - bx).r + source.sample(s, uc + oR + bx).r);
        float g = 0.5 * (source.sample(s, uc - bx).g + source.sample(s, uc + bx).g);
        float b = 0.5 * (source.sample(s, uc + oB - bx).b + source.sample(s, uc + oB + bx).b);
        float3 color = float3(r, g, b);

        // Halation: a wide, faint glow from four far taps.
        float2 hs = stp * 2.5;
        float3 halo = source.sample(s, uc + float2( hs.x,  hs.y)).rgb
                    + source.sample(s, uc + float2(-hs.x,  hs.y)).rgb
                    + source.sample(s, uc + float2( hs.x, -hs.y)).rgb
                    + source.sample(s, uc + float2(-hs.x, -hs.y)).rgb;
        color += halo * 0.25 * 0.10;

        // Contrast: half-strength S-curve, a little more saturation.
        color = clamp(color, 0.0, 1.0);
        color = mix(color, color * color * (3.0 - 2.0 * color), 0.55);
        float luma = dot(color, float3(0.299, 0.587, 0.114));
        color = mix(float3(luma), color, 1.12);

        // Scanlines on the curved glass, drifting slowly downward.
        float phase = uc.y * outSize.y / lineH - time * 0.75;
        color *= 0.74 + 0.26 * (0.5 + 0.5 * cos(6.2831853 * phase));

        // Every other column a little darker.
        float maskW = max(1.0, floor(lineH / 3.0));
        color *= (fmod(floor(in.position.x / maskW), 2.0) < 1.0) ? 1.0 : 0.84;

        // Lift what the scanlines and mask took, then darken toward the rim of the glass.
        color *= 1.16;
        color *= 1.0 - 0.42 * smoothstep(0.3, 2.0, dot(cw, cw));

        // Fine grain, new every frame.
        color += (cm_hash(in.position.xy + float2(float(uniforms.frameCount % 977u) * 13.0, 0.0)) - 0.5) * 0.045;

        color = clamp(color, 0.0, 1.0) * inside;
        color = mix(original, color, intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);
        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - Water Damage — LCD ingress (Lite, never reads the screen)
    //
    // Maik's "Water Damage - LCD Ingress": liquid creeping in at the bottom-right corner as an
    // outer low sheet, a steep capillary tongue along the bezel and a brighter reservoir at the
    // bottom, with broken drying deposits along one front. It does not move, so the Lite
    // overlay draws it once. Left of 65 % of the width the input comes back untouched.

    private static let waterDamageShader = """
    float ingressHash(float2 cell) {
        uint2 v = as_type<uint2>(int2(cell));
        uint h = v.x * 1597334677u ^ v.y * 3812015801u;
        h ^= h >> 16; h *= 2246822519u; h ^= h >> 13;
        return float(h) / 4294967296.0;
    }
    float grain(float2 p) {
        float2 cell = floor(p), t = smoothstep(0.0, 1.0, fract(p));
        return mix(mix(ingressHash(cell), ingressHash(cell + float2(1,0)), t.x),
                   mix(ingressHash(cell + float2(0,1)), ingressHash(cell + 1), t.x), t.y);
    }

    // Premultiplied "over".
    void ingressOver(thread float3& P, thread float& A, float3 c, float a) {
        P = c * a + P * (1.0 - a); A = a + A * (1.0 - a);
    }

    fragment float4 fragment_main(VertexOut in [[stage_in]], constant Uniforms& u [[buffer(0)]],
                                  texture2d<float> source [[texture(0)]], sampler s [[sampler(0)]]) {
        float4 src = source.sample(s, in.texCoord);
        float2 uv = in.position.xy / u.outputSize.xy;
        float strength = saturate(u.intensity);
        if (strength == 0 || uv.x <= 0.65) return src;
        // Distance from the right and bottom edges, in units of panel height.
        float2 p = (u.outputSize.xy - in.position.xy) / u.outputSize.y;
        float x = p.x, h = p.y;
        float space = min(1.0, 0.35 * u.outputSize.x / (0.53 * u.outputSize.y));
        x /= space;
        if (x > 0.53) return src;
        float mottling = grain(p * 18.0 + 2.4);
        float warp = (mottling - 0.5) * 0.014 + (grain(p * 71.0) - 0.5) * 0.004;
        float px = 1.0 / (u.outputSize.y * space);
        // Outer low-reaching sheet, steep capillary tongue along the bezel, and a brighter
        // bottom reservoir. Each has a separate front and a different optical transition.
        float outerDistance = 0.505 * pow(saturate(1.0 - h / 0.62), 0.62) - x + warp;
        float outer = smoothstep(-0.006, 0.003, outerDistance) * (1.0 - smoothstep(0.54,0.64,h));
        float tongueDistance = 0.023 + 0.21 * exp(-6.3*h) + 0.009*sin(10.0*h+1.0) - x + warp;
        float tongue = smoothstep(-0.003-px,0.004+px,tongueDistance) * (1.0-smoothstep(0.83,0.98,h));
        float reservoirDistance = 0.19 * pow(saturate(1.0 - h / 0.37), 1.7) - x + warp;
        float reservoir = smoothstep(-0.006,0.008,reservoirDistance) * (1.0-smoothstep(0.30,0.38,h));

        // Broken drying deposits grow along short portions of a front; no repeated dots.
        float seam = exp(-abs(reservoirDistance + 0.018) / 0.017);
        float islands = grain(p * float2(110,75)) * 0.53 + grain(p * 240.0) * 0.29
                      + grain(p * 510.0) * 0.18;
        float residue = smoothstep(0.54,0.57,islands) * smoothstep(0.28,0.60,mottling)
                      * seam * (1.0-smoothstep(0.18,0.29,h));
        // An even veil: no blurred shadow along the tongue, no mottled clouds in the sheet.
        float veil = outer * 0.085;
        float light = 0.07*tongue + 0.19*reservoir;
        float scatter = 0.027*outer + 0.030*tongue + 0.052*reservoir;

        // The corner, as in the photos: crisp darker lines on two fronts, a mottled darker band
        // just above the reservoir with short colour streaks hanging from it, and ragged grey
        // islands of every size inside the reservoir, densest along its front.
        float edgeMask = 1.0 - smoothstep(0.54, 0.64, h);
        float outerLine = (1.0 - smoothstep(0.6 * px, 2.0 * px, abs(outerDistance - 0.002))) * edgeMask;
        float resLine = (1.0 - smoothstep(0.6 * px, 2.2 * px, abs(reservoirDistance - 0.003)))
                      * (1.0 - smoothstep(0.30, 0.38, h));
        float bandIn = smoothstep(-px, px, reservoirDistance + 0.045) * (1.0 - smoothstep(-px, px, reservoirDistance))
                     * (1.0 - smoothstep(0.34, 0.42, h));
        float blotch = grain(p * float2(48.0, 30.0)) * 0.6 + grain(p * 150.0) * 0.4;
        float band = bandIn * (0.55 + 0.45 * step(0.5, blotch));
        float isl = grain(p * float2(64.0, 46.0)) * 0.5 + grain(p * 170.0) * 0.32 + grain(p * 430.0) * 0.18;
        float front = exp(-max(reservoirDistance, 0.0) / 0.035);
        float islandsIn = step(0.66 - 0.10 * front, isl) * reservoir;
        float col = floor(in.position.x / max(1.0, u.outputSize.y / 600.0));
        float ch = ingressHash(float2(col, 7.0));
        float len = 0.015 + 0.06 * ingressHash(float2(col, 8.0));
        // From the top of the band down into the reservoir, `len` long.
        float streak = step(0.86, ch) * step(-0.045, reservoirDistance) * step(reservoirDistance, len - 0.045)
                     * (1.0 - smoothstep(0.30, 0.36, h));
        float3 streakTint = ch > 0.95 ? float3(0.75, 1.0, 0.70) : ch > 0.905 ? float3(1.0, 0.62, 0.92) : float3(0.95, 0.55, 0.70);

        // Drawn as an overlay without reading the screen, so it can be drawn once: the light
        // loss is black laid over at that opacity (exactly the multiplication), the scattered
        // light and the pooled backlight are warm white laid over it. shortcut: the pooled
        // light lifts black slightly where a multiplication would not; exact only with capture.
        float3 P = float3(0.0);
        float A = 0.0;
        ingressOver(P, A, float3(0.0), saturate(veil + residue * 0.32) * strength);
        ingressOver(P, A, float3(0.0), saturate(band * 0.08 + outerLine * 0.16 + resLine * 0.20
                                                + islandsIn * 0.26) * strength);
        ingressOver(P, A, streakTint, streak * 0.20 * strength);
        ingressOver(P, A, float3(1.0, 0.98, 0.91), scatter * strength);
        ingressOver(P, A, float3(1.0, 0.96, 0.80), light * 0.5 * strength);

        // Composite over whatever is below: the screen (a real source) or nothing (Lite).
        float outA = A + src.a * (1.0 - A);
        if (outA <= 0.0) return float4(0.0);
        float3 outPremul = P + src.rgb * src.a * (1.0 - A);
        return float4(outPremul / outA, outA);
    }
    """

    // MARK: - Pixel Errors — an inversion pattern in one corner (reads the screen, Lastenheft 58a S01)
    //
    // Short bright segments one physical pixel high, every other row shifted, in a zone in the
    // upper left third with a soft, uneven edge. Strongest on blue and cyan midtones, faint on
    // grey, next to nothing on black and white. Fixed: no time, so it is drawn only when the
    // screen changes.

    private static let lcdPixelErrorsShader = """
    float pe_hash(float2 p) {
        uint2 q = uint2(int2(p));
        uint h = q.x * 1597334677u ^ q.y * 3812015801u;
        h = (h ^ (h >> 16)) * 0x7feb352du;
        h ^= h >> 15;
        return float(h) * (1.0 / 4294967295.0);
    }
    float pe_noise(float2 p) {
        float2 c = floor(p), t = smoothstep(0.0, 1.0, fract(p));
        return mix(mix(pe_hash(c), pe_hash(c + float2(1, 0)), t.x), mix(pe_hash(c + float2(0, 1)), pe_hash(c + 1), t.x), t.y);
    }

    fragment float4 fragment_main(VertexOut in [[stage_in]], constant Uniforms& u [[buffer(0)]],
                                  texture2d<float> source [[texture(0)]], sampler s [[sampler(0)]]) {
        float4 src = source.sample(s, in.texCoord);
        float strength = saturate(u.intensity);
        if (strength == 0) return src;
        // The zone: an ellipse quarter from the top left corner, its edge frayed and soft.
        float2 uv = in.position.xy / u.outputSize.xy;
        float edge = 0.18 * (pe_noise(uv * 7.0) - 0.5) + 0.08 * (pe_noise(uv * 23.0 + 5.0) - 0.5);
        // Stronger spreads it: at full strength the zone reaches 42 % across and 48 % down.
        float reach = 0.6 + 0.4 * saturate(strength);
        float zone = smoothstep(1.0, 0.62, length(uv / (float2(0.42, 0.48) * reach)) + edge);
        if (zone <= 0) return src;
        // Segments in physical pixels: rows two apart, every other one shifted by one or two.
        float2 px = floor(in.position.xy);
        float row = px.y;
        if (fmod(row, 2.0) != 0.0) return src;
        float shift = fmod(row, 4.0) == 0.0 ? 0.0 : 1.0 + step(0.5, pe_hash(float2(floor(row / 64.0), 3.0)));
        float x = px.x + shift;
        float cell = floor(x / 8.0);
        float h = pe_hash(float2(cell, row));
        float length_ = 2.0 + floor(4.0 * pe_hash(float2(cell, row + 1.0)));   // two to five pixels
        float lit = step(0.28, h) * step(fmod(x, 8.0), length_ - 1.0);
        if (lit == 0) return src;
        // Midtones carry it, blue and cyan most.
        float l = dot(src.rgb, float3(0.299, 0.587, 0.114));
        float mid = 4.0 * l * (1.0 - l);
        float cyan = saturate(src.b - 0.5 * src.r);
        float amount = 0.08 * saturate(strength) * zone * mid * (0.35 + 0.65 * cyan);
        return float4(saturate(src.rgb + amount), src.a);
    }
    """

    // MARK: - LCD Image Retention — the ghost of a bar that stood too long (overlay, Lastenheft 58a S02)
    //
    // A drawn silhouette, never the screen: `layout` 0 is a Windows taskbar along the bottom,
    // twice its height, with a start button and a few buttons (2: Vista's and 7's round orb);
    // 1 a Mac menu bar along the top and the outline of a dock. Darker inside, lighter along
    // the edges, 2.5 % at full strength. The overlay fades its window, so the shader stands still.

    private static let lcdImageRetentionShader = """
    float ir_box(float2 p, float2 lo, float2 hi, float soft) {
        float2 d = max(lo - p, p - hi);
        return 1.0 - smoothstep(0.0, soft, max(d.x, d.y));
    }

    fragment float4 fragment_main(VertexOut in [[stage_in]], constant Uniforms& u [[buffer(0)]],
                                  texture2d<float> source [[texture(0)]], sampler s [[sampler(0)]]) {
        float4 src = source.sample(s, in.texCoord);
        float strength = saturate(u.intensity);   // 2.5 % at full strength (Lastenheft: 6 % at most)
        if (strength == 0) return src;
        float2 size = u.outputSize.xy, p = in.position.xy;   // physical pixels, top left
        float unit = size.y / 768.0;                          // a point of a 1366 x 768 desktop
        float soft = 2.0;
        float dark = 0.0, light = 0.0;
        if (u.layout < 0.5 || u.layout > 1.5) {
            // The taskbar, two rows high, and its buttons.
            float2 lo = float2(0.0, size.y - 60.0 * unit), hi = size;
            float bar = ir_box(p, lo, hi, soft);
            dark += bar;
            light += bar * (1.0 - ir_box(p, lo + soft, hi - soft, soft));
            if (u.layout > 1.5) {
                float r = length(p - float2(24.0 * unit, size.y - 45.0 * unit));
                light += 1.0 - smoothstep(0.0, soft, abs(r - 18.0 * unit));
            } else {
                light += ir_box(p, float2(4.0 * unit, size.y - 56.0 * unit), float2(70.0 * unit, size.y - 34.0 * unit), soft);
            }
            for (int i = 0; i < 3; i++) {
                float x0 = (80.0 + 165.0 * float(i)) * unit;
                float b = ir_box(p, float2(x0, size.y - 56.0 * unit), float2(x0 + 158.0 * unit, size.y - 34.0 * unit), soft);
                light += 0.7 * (b - ir_box(p, float2(x0, size.y - 56.0 * unit) + soft, float2(x0 + 158.0 * unit, size.y - 34.0 * unit) - soft, soft));
            }
        } else {
            // The menu bar, and the dock's outline.
            float menu = ir_box(p, float2(0.0), float2(size.x, 22.0 * unit), soft);
            dark += menu;
            light += menu - ir_box(p, float2(0.0), float2(size.x, 22.0 * unit - soft), soft);
            float2 lo = float2(size.x * 0.25, size.y - 62.0 * unit), hi = float2(size.x * 0.75, size.y - 4.0 * unit);
            float dock = ir_box(p, lo, hi, soft);
            light += dock - ir_box(p, lo + 2.0 * soft, hi - 2.0 * soft, soft);
            dark += 0.5 * ir_box(p, lo + 2.0 * soft, hi - 2.0 * soft, soft);
        }
        // Black and white laid over at a few per cent: a mid grey moves by half of it.
        float a = 0.05 * strength;
        float darkA = saturate(dark) * a, lightA = saturate(light) * a;
        float3 P = float3(1.0) * lightA;
        float A = lightA;
        P = P * (1.0 - darkA); A = darkA + A * (1.0 - darkA);
        float outA = A + src.a * (1.0 - A);
        if (outA <= 0.0) return float4(0.0);
        return float4((P + src.rgb * src.a * (1.0 - A)) / outA, outA);
    }
    """

    // MARK: - Broken LCD — zones of failed columns (reads the screen)
    //
    // Columns are counted in SOURCE pixels, so every broken line is one panel column wide and
    // a repeated column carries the real picture of its neighbour. Seeds are fixed: the damage
    // sits in the same place every frame; only a few columns flicker now and then.

    private static let lcdBrokenShader = """
    uint lb_u(uint x) {
        x ^= x >> 16; x *= 0x7feb352du; x ^= x >> 15; x *= 0x846ca68bu; x ^= x >> 16;
        return x;
    }
    float lb_h(uint x) { return float(lb_u(x)) * (1.0 / 4294967295.0); }

    // One broken column: returns the new colour. `col` in source pixels.
    float3 lb_column(float col, float y, float3 c, float W,
                     texture2d<float> source, sampler s, uint seed, float flick) {
        uint ci = uint(col);
        // Some runs of 6 columns share one state, so wider bars appear among the hairlines.
        uint band = ci / 6u;
        uint key = lb_h(band * 7u + seed) < 0.25 ? band * 131u + 17u : ci;
        float h = lb_h(key * 3u + seed);
        uint ch = lb_u(key * 5u + seed) % 3u;
        if (flick > 0.5) return lb_h(ci + seed) < 0.5 ? float3(0.0) : float3(1.0);
        if (h < 0.17) return float3(0.02);
        if (h < 0.28) return float3(0.96);
        if (h < 0.52) { c[ch] = 1.0; return c; }                    // one channel stuck on
        if (h < 0.70) { c[ch] = 0.0; return c; }                    // one channel dead
        if (h < 0.92) {                                             // repeats a neighbour
            float off = 2.0 + floor(lb_h(key * 11u + seed) * 38.0);
            float sx = (max(col - off, 0.0) + 0.5) / W;
            return source.sample(s, float2(sx, y)).rgb;
        }
        return c * float3(0.75, 0.35, 0.95);                        // purple cast
    }

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 srcSize = uniforms.sourceSize.xy;
        float intensity = uniforms.intensity;
        uint tick = uniforms.frameCount / 10u;           // six flicker chances a second
        float3 original = source.sample(s, uv).rgb;
        float3 color = original;

        float W = srcSize.x, Hs = srcSize.y;
        float2 sp = floor(uv * srcSize);
        float col = sp.x;
        float xn = (col + 0.5) / W;
        float unit = max(1.0, Hs / 1080.0);              // 1080p pixel in source pixels

        // Zone 1 (left): sparse pale lines around a wide pink stripe.
        float z1 = (xn - 0.085) / 0.075;
        if (z1 >= 0.0 && z1 < 1.0) {
            float env = pow(sin(3.14159 * z1), 0.6);
            uint ci = uint(col);
            if (lb_h(ci * 13u + 101u) < 0.35 * env) {
                float flick = (lb_h(ci * 29u + tick * 7919u) > 0.996) ? 1.0 : 0.0;
                color = lb_column(col, uv.y, color, W, source, s, 101u, flick);
            }
            float sx = (xn - 0.114) / 0.024;              // the pink stripe
            if (sx >= 0.0 && sx < 1.0) {
                float3 pink = float3(1.0, 0.76, 0.93);
                float h = lb_h(ci * 17u + 5u);
                color = h > 0.85 ? float3(1.0, 0.95, 0.98) : mix(original, pink, 0.94 - 0.1 * h);
            }
        }

        // Zone 2 (middle): a dense block of coloured, black, white and repeated columns.
        float z2 = (xn - 0.53) / 0.06;
        if (z2 >= 0.0 && z2 < 1.0) {
            float env = pow(sin(3.14159 * z2), 0.35);
            uint ci = uint(col);
            if (lb_h(ci * 13u + 202u) < 0.6 * env) {
                float flick = (lb_h(ci * 29u + tick * 7919u + 3u) > 0.996) ? 1.0 : 0.0;
                color = lb_column(col, uv.y, color, W, source, s, 202u, flick);
            }
        }

        // About fourteen dead, dark and stuck pixels (1080p-sized) scattered over the panel.
        uint2 blk = uint2(sp / unit);
        uint bh = lb_u(blk.x * 73856093u ^ blk.y * 19349663u ^ 501u);
        if (float(bh) * (1.0 / 4294967295.0) < 14.0 / (1920.0 * 1080.0)) {
            uint kind = (bh >> 3) % 4u;
            color = kind == 0u ? float3(0.0) : kind == 1u ? float3(1.0)
                  : kind == 2u ? float3(0.0, 1.0, 0.0) : color * 0.3;
        }

        color = mix(original, color, intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);
        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - CRT Damage — a failing tube (reads the screen)

    private static let crtDamageShader = "#define RED_GUN float3(0.22, 1.03, 1.0)\n" + crtDamageBody
    /// The same failing tube with all three guns working: the damage without the cyan cast.
    private static let crtBrokenShader = "#define RED_GUN float3(1.0)\n" + crtDamageBody
    private static let crtDamageBody = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 outSize = uniforms.outputSize.xy;
        float intensity = uniforms.intensity;
        float time = float(uniforms.frameCount) / 60.0;
        float3 original = source.sample(s, uv).rgb;

        // Slight barrel with a thin black border; mains hum sways the raster a fraction.
        float2 c = uv * 2.0 - 1.0;
        float r2 = dot(c, c);
        float2 cd = c * (1.0 + 0.025 * r2) / 1.025;           // edges stay, corners round off
        cd.x += 0.0007 * sin(uv.y * 9.0 - time * 6.2831853 * 0.8);
        float2 ud = cd * 0.5 + 0.5;
        float inside = 1.0 - smoothstep(0.994, 1.0, max(abs(cd.x), abs(cd.y)));

        // A "line" is a 1080p row, whatever the screen.
        float2 lu = float2(outSize.y / outSize.x, 1.0) / 1080.0;

        // Misconvergence: red and blue land beside green, more so toward the edges.
        float2 oR = lu * (float2( 2.4, -1.0) + cd * float2(2.0, 1.2));
        float2 oB = lu * (float2(-2.0,  1.3) - cd * float2(1.4, 0.9));
        float3 color = float3(source.sample(s, ud + oR).r,
                              source.sample(s, ud).g,
                              source.sample(s, ud + oB).b);

        // Vertical ghost: the picture again, 2.6 lines lower, at 30 %.
        float3 ghost = source.sample(s, ud - float2(0.0, 2.6) * lu).rgb;
        color = mix(color, ghost, 0.3);

        // The red gun is nearly gone, which leaves the picture cyan (not in Broken CRT).
        color *= RED_GUN;

        // A thin dark line across the glass, lighter along its upper side.
        float aspect = outSize.x / outSize.y;
        float2 q = float2(uv.x * aspect, uv.y);
        float2 A = float2(0.0, 0.88), B = float2(aspect, 0.56);
        float2 dir = normalize(B - A);
        float sd = (dir.x * (q.y - A.y) - dir.y * (q.x - A.x)) * 1080.0;   // 1080p px, + below
        float along = dot(q - A, dir) / length(B - A);
        float fade = smoothstep(0.10, 0.30, along);
        color = mix(color, color * 0.3, (1.0 - smoothstep(0.6, 1.4, abs(sd))) * 0.85 * fade);
        color += 0.18 * exp(-((sd + 2.2) / 0.9) * ((sd + 2.2) / 0.9)) * fade;

        // Brighter toward the corners, a slow hum band rolling up the picture.
        color *= 1.0 + 0.22 * smoothstep(0.4, 1.8, r2);
        color *= 1.0 + 0.035 * sin(6.2831853 * (uv.y + time * 0.2));

        color = clamp(color, 0.0, 1.0) * inside;
        color = mix(original, color, intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);
        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - Worn CRT — an office tube after twenty years, still in use (reads the screen)
    //
    // The idea of wear that stays at the rim and leaves the middle to read comes from Glow
    // (DefyWish/glow-terminal); the shader is our own. Nothing in it moves, so it rests with a
    // still picture, and the picture is not bent, so a click lands where it is seen.

    private static let crtWornShader = """
    float wornBump(float x) { float u = clamp(1.0 - abs(x), 0.0, 1.0); return u * u * (3.0 - 2.0 * u); }

    float wornGrain(float2 cell) {
        float3 a = fract(float3(cell.xyx) * float3(0.1031, 0.1030, 0.0973));
        a += dot(a, a.yzx + 33.33);
        return fract((a.x + a.y) * a.z) - 0.5;
    }

    // A scratch from a to b: a light edge with a dark one beside it, running out at both ends.
    float wornScratch(float2 p, float2 a, float2 b, float w) {
        float2 v = b - a;
        float f = dot(p - a, v) / dot(v, v);
        float d = dot(p - a, normalize(float2(-v.y, v.x))) + 0.004 * f * (1.0 - f);
        return smoothstep(0.0, 0.2, min(f, 1.0 - f)) * (wornBump(d / w) - 0.8 * wornBump(d / w - 1.4));
    }

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 outSize = uniforms.outputSize.xy;
        float3 original = source.sample(s, uv).rgb;

        float2 c = uv * 2.0 - 1.0;
        float rim = smoothstep(0.35, 1.7, dot(c, c));                  // 0 in the middle, 1 in the corners
        float2 lu = float2(outSize.y / outSize.x, 1.0) / 1080.0;       // a 1080p line, whatever the screen

        // Focus and convergence have drifted, toward the rim only.
        float2 off = lu * c * 1.2 * rim;
        float3 color = float3(source.sample(s, uv + off).r, original.g, source.sample(s, uv - off).b);
        float2 r = lu * 1.5;
        float3 soft = 0.25 * (source.sample(s, uv + float2(r.x, 0.0)).rgb + source.sample(s, uv - float2(r.x, 0.0)).rgb
                            + source.sample(s, uv + float2(0.0, r.y)).rgb + source.sample(s, uv - float2(0.0, r.y)).rgb);
        color = mix(color, soft, 0.10 + 0.3 * rim);

        // Tired phosphor: yellowed, less light, black no longer quite black. Two places are weaker still.
        color = color * float3(0.97, 0.94, 0.84) + float3(0.022, 0.021, 0.017);
        color *= 1.0 - 0.20 * wornBump(length((uv - float2(0.84, 0.74)) * float2(1.0, 1.2)) / 0.34)
                     - 0.14 * wornBump(length((uv - float2(0.13, 0.20)) * float2(1.0, 1.1)) / 0.30);

        // Inches from the corners, in screen heights: a loudspeaker stood at the upper right.
        float2 right = float2((1.0 - uv.x) * outSize.x / outSize.y, uv.y);
        float2 left = float2(uv.x * outSize.x / outSize.y, uv.y);
        float magnet = length(right - float2(0.02, 0.04));
        color *= 1.0 + float3(0.02, -0.26, 0.04) * wornBump(magnet / 0.34)
                     + float3(-0.10, 0.03, -0.03) * wornBump((magnet - 0.34) / 0.16);

        // Scan lines on whole pixels, so they cannot beat against the panel.
        float pitch = max(3.0, round(outSize.y / 480.0));
        color *= 1.0 - 0.13 * step(pitch - 1.0, fmod(floor(uv.y * outSize.y), pitch));

        // Scratches and one wiped arc on the glass, all at the rim.
        float w = max(1.2 / outSize.y, 0.0011);
        float marks = wornScratch(right, float2(0.30, 0.83), float2(0.07, 0.70), w)
            + 0.6 * wornScratch(right, float2(0.22, 0.84), float2(0.11, 0.77), w)
            + 0.8 * wornScratch(right, float2(0.12, 0.93), float2(0.05, 0.61), w)
            + 0.7 * wornScratch(left, float2(0.06, 0.17), float2(0.29, 0.10), w)
            + 0.5 * wornScratch(left, float2(0.10, 0.19), float2(0.22, 0.15), w)
            + 0.8 * wornScratch(left, float2(0.20, 0.96), float2(0.31, 0.86), w);
        float arc = length(left - float2(0.55, 0.35));
        float wipe = wornBump((arc - 0.60) / 0.022) * wornBump((left.x - 0.22) / 0.20) * step(0.5, left.y);
        color += float3(1.0, 0.95, 0.83) * (0.20 * marks + wipe * (0.022 + 0.020 * sin(arc * 1400.0)));

        // Dust baked onto the rim, and the mask's soft dark edge.
        color += 0.05 * rim * wornGrain(floor(uv * outSize / 2.0));
        float2 px = (1.0 - abs(c)) * outSize / outSize.y;              // distance to the edges, 2 = the height
        color *= 1.0 - 0.45 * exp(-min(px.x, px.y) * 45.0);

        color = mix(original, clamp(color, 0.0, 1.0), uniforms.intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);
        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - zfast CRT — scanlines + chromatic aberration, NO barrel distortion

    private static let zfastCRTShader = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 texSize = uniforms.sourceSize.xy;
        float intensity = uniforms.intensity;

        float3 original = source.sample(s, uv).rgb;

        // Scanline effect
        float scanlineWeight = 0.25 * intensity;
        float scanline = sin(uv.y * texSize.y * M_PI_F) * 0.5 + 0.5;
        scanline = mix(1.0, scanline, scanlineWeight);

        // Chromatic aberration
        float aberration = 0.0008 * intensity;
        float r = source.sample(s, uv + float2(aberration, 0)).r;
        float g = source.sample(s, uv).g;
        float b = source.sample(s, uv - float2(aberration, 0)).b;
        float3 color = float3(r, g, b);

        color *= scanline;

        // Subtle warm tint
        color *= float3(1.02, 1.0, 0.98);

        // Mix with original based on intensity
        color = mix(original, color, intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);

        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - CRT Lottes — scanlines + shadow mask, subtle curvature

    private static let crtLottesShader = """
    float3 toLinear_l(float3 c) { return pow(c, float3(2.2)); }
    float3 toSRGB_l(float3 c) { return pow(c, float3(1.0 / 2.2)); }

    float3 fetch_l(texture2d<float> tex, sampler s, float2 uv, float2 texSize, float2 off) {
        float2 pos = (floor(uv * texSize + off) + 0.5) / texSize;
        return toLinear_l(tex.sample(s, pos).rgb);
    }

    float scanGauss_l(float dist) {
        return exp2(-6.0 * dist * dist);
    }

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 texSize = uniforms.sourceSize.xy;
        float intensity = uniforms.intensity;

        float3 original = source.sample(s, uv).rgb;

        float2 pos = uv * texSize;
        float2 fp = fract(pos);

        // 3-tap horizontal filter
        float3 c0 = fetch_l(source, s, uv, texSize, float2(-1, 0));
        float3 c1 = fetch_l(source, s, uv, texSize, float2(0, 0));
        float3 c2 = fetch_l(source, s, uv, texSize, float2(1, 0));

        float w0 = scanGauss_l(fp.x + 1.0);
        float w1 = scanGauss_l(fp.x);
        float w2 = scanGauss_l(fp.x - 1.0);
        float wTotal = w0 + w1 + w2;
        float3 color = (c0 * w0 + c1 * w1 + c2 * w2) / wTotal;

        // Scanlines
        float scanline = scanGauss_l(fp.y - 0.5);
        color *= scanline * 1.2 + 0.2;

        // Shadow mask (RGB triad)
        float maskStr = 0.25 * intensity;
        float maskR = 1.0 + maskStr * sin(pos.x * M_PI_F * 2.0 / 3.0);
        float maskG = 1.0 + maskStr * sin(pos.x * M_PI_F * 2.0 / 3.0 + 2.094);
        float maskB = 1.0 + maskStr * sin(pos.x * M_PI_F * 2.0 / 3.0 + 4.189);
        color *= float3(maskR, maskG, maskB);

        color = toSRGB_l(color);

        // Mix with original
        color = mix(original, color, intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);

        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - CRT Geom — scanlines + phosphor mask, NO barrel distortion

    private static let crtGeomShader = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 texSize = uniforms.sourceSize.xy;
        float intensity = uniforms.intensity;

        float3 original = source.sample(s, uv).rgb;
        float3 color = original;

        // Scanlines
        float scanStr = 0.15 * intensity;
        float scanline = 1.0 - scanStr + scanStr * sin(uv.y * texSize.y * M_PI_F * 2.0);
        color *= scanline;

        // Phosphor mask
        float maskStr = 0.12 * intensity;
        float mask = 1.0 - maskStr + maskStr * sin(uv.x * texSize.x * M_PI_F * 2.0);
        color *= mask;

        // Warm phosphor tint
        color *= mix(float3(1.0), float3(1.04, 1.0, 0.96), intensity);

        // Slight bloom
        float3 bloom = source.sample(s, uv, level(2.0)).rgb;
        color += bloom * 0.03 * intensity;

        color = mix(original, color, intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);

        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - VHS

    private static let vhsShader = """
    float rand_v(float2 co) {
        return fract(sin(dot(co, float2(12.9898, 78.233))) * 43758.5453);
    }

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float time = float(uniforms.frameCount) / 60.0;
        float2 texSize = uniforms.sourceSize.xy;
        float intensity = uniforms.intensity;

        float3 original = source.sample(s, uv).rgb;

        // Tracking noise
        float jitter = rand_v(float2(floor(uv.y * texSize.y), time)) * 0.003 - 0.0015;
        uv.x += jitter * intensity;

        // Occasional glitch bands
        float band = step(0.99, rand_v(float2(floor(time * 3.0), floor(uv.y * 20.0))));
        uv.x += band * (rand_v(float2(time, uv.y)) * 0.02 - 0.01) * intensity;

        // Head-switching noise at bottom
        float headSwitch = smoothstep(0.97, 1.0, uv.y);
        uv.x += headSwitch * sin(time * 30.0 + uv.y * 100.0) * 0.02 * intensity;

        // Chromatic aberration
        float spread = 0.003 * intensity;
        float r = source.sample(s, uv + float2(spread, 0)).r;
        float g = source.sample(s, uv).g;
        float b = source.sample(s, uv - float2(spread, 0)).b;
        float3 color = float3(r, g, b);

        // Noise
        float noise = (rand_v(float2(uv.x * time, uv.y * time)) - 0.5) * 0.06 * intensity;
        color += noise;

        // Scanlines
        float scanline = 1.0 - 0.08 * intensity + 0.08 * intensity * sin(uv.y * texSize.y * M_PI_F * 0.5);
        color *= scanline;

        // Desaturate slightly
        float luma = dot(color, float3(0.299, 0.587, 0.114));
        color = mix(color, float3(luma), 0.15 * intensity);

        // Softness
        float3 blurred = source.sample(s, uv + float2(0.001, 0)).rgb * 0.25
                       + source.sample(s, uv - float2(0.001, 0)).rgb * 0.25
                       + color * 0.5;
        color = mix(color, blurred, 0.3 * intensity);

        color *= 1.0 - headSwitch * 0.4 * intensity;

        color = mix(original, clamp(color, 0.0, 1.0), intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);

        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - LCD Grid

    private static let lcdGridShader = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 outputSize = uniforms.outputSize.xy;
        float intensity = uniforms.intensity;
        float3 original = source.sample(s, uv).rgb;
        float3 color = original;

        float2 pixelPos = uv * outputSize;
        float subpixel = fmod(pixelPos.x, 3.0);

        float3 mask;
        if (subpixel < 1.0) {
            mask = float3(1.0, 0.3, 0.3);
        } else if (subpixel < 2.0) {
            mask = float3(0.3, 1.0, 0.3);
        } else {
            mask = float3(0.3, 0.3, 1.0);
        }

        float gap = smoothstep(0.0, 0.15, fract(pixelPos.x / 3.0))
                  * smoothstep(1.0, 0.85, fract(pixelPos.x / 3.0));
        float vgap = smoothstep(0.0, 0.1, fract(pixelPos.y))
                   * smoothstep(1.0, 0.9, fract(pixelPos.y));

        float3 lcd = color * mask * gap * vgap * 1.6;
        lcd += float3(0.02, 0.02, 0.025);

        color = mix(original, clamp(lcd, 0.0, 1.0), intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);

        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - LCD 3x — sine-based RGB subpixel columns + scanlines (Public Domain, Gigaherz)


    /// Definition, as one knob. Contrast, saturation and a light unsharp mask move together,
    /// because "washed out" is never one of the three on its own.
    /// Metal that yields `flat`: 1.0 where the picture is smooth, 0.0 where it carries fine
    /// detail. Multiply any raster by it.
    ///
    /// This is the hinge of both era shaders. A scanline or a cell grid on a 1x 1080p screen
    /// needs three screen pixels to be resolved at all, and three screen pixels is also exactly
    /// the height of the stroke of the text you are reading. Applied everywhere, a raster
    /// strong enough to be seen on the wallpaper is strong enough to eat 9pt type — which is
    /// why every previous attempt ended up either "too coarse" or, once turned down far enough
    /// to be safe, nothing but a tone curve. Gating solves the conflict instead of splitting the
    /// difference: the raster lives on wallpaper, window fills, title bars and the dock, and
    /// stops at the edge of anything with detail in it. Text keeps its full contrast because the
    /// shader never touches it.
    private static func detailGate(_ strength: Double) -> String {
        guard strength > 0.0001 else { return "            float flat = 0.0;" }
        return """
            float2 gtexel = 1.0 / uniforms.outputSize.xy;
            float3 gnb = (source.sample(s, uv + float2(gtexel.x, 0.0)).rgb
                        + source.sample(s, uv - float2(gtexel.x, 0.0)).rgb
                        + source.sample(s, uv + float2(0.0, gtexel.y)).rgb
                        + source.sample(s, uv - float2(0.0, gtexel.y)).rgb) * 0.25;
            float3 gd = abs(original - gnb);
            float detail = max(max(gd.r, gd.g), gd.b);
            float flat = 1.0 - smoothstep(0.03, 0.14, detail);
        """
    }

    // MARK: - Era shaders

    /// The flat panel of the Windows Me and XP years, at `cell` screen pixels per simulated
    /// pixel.
    ///
    /// Deliberately does NOT quantise the picture to that grid. A real 1024x768 TFT was visible
    /// because its pixels were large against what it showed; reproducing that literally on a
    /// modern display means throwing away the resolution you actually read text with. So the
    /// structure is drawn OVER the sharp image, and only where there is nothing to damage: the
    /// thin dark matrix between cells and a hint of RGB stripe, both faded out by `flat`.
    ///
    /// The black floor is deliberately tiny. An earlier version lifted it to 0.013, which is
    /// more than an order of magnitude past what a TN panel of the day actually did (a 400:1
    /// static contrast is 0.0025 of the white, not 0.013) and it is the single thing that made
    /// the picture read as washed out. Head on, those panels were the opposite of hazy: flat,
    /// cool and clinical, with hard edges and no bloom.
    private static func lcdTFT(_ cell: Int, _ matrixStrength: Double = 0.22) -> String {
        let stripeAmplitude = 0.06 * (matrixStrength / 0.22)
        return """
        fragment float4 fragment_main(
            VertexOut in [[stage_in]],
            constant Uniforms& uniforms [[buffer(0)]],
            texture2d<float> source [[texture(0)]],
            sampler s [[sampler(0)]]
        ) {
            float2 uv = in.texCoord;
            float intensity = uniforms.intensity;
            float3 original = source.sample(s, uv).rgb;

        \(detailGate(matrixStrength))

            const float CELL = \(cell).0;
            float2 px = uv * uniforms.outputSize.xy;
            float2 f = fract(px / CELL);
            float structure = intensity * flat;

            // A triad needs three screen pixels to average back to neutral, which is why the
            // cell is three and not two: at two, each screen pixel lands on ONE channel and a
            // strong mask does not read as subpixels, it dyes the desktop. Carried as a smooth
            // cosine so it degrades into a tint rather than a stripe if it ever falls below the
            // raster, and mean-cancelled so what is left is chroma variation and not a cast.
            float3 phase = float3(0.0, 2.09439510239, 4.18879020479);
            float3 t = \(stripeAmplitude) * structure * cos(f.x * 6.28318530718 - phase);
            t -= (t.r + t.g + t.b) / 3.0;
            float3 tint = 1.0 + t;

            // The black matrix: exactly ONE dark screen pixel per cell in each axis, hard edged.
            // A first version used a smoothstep falloff from the cell boundary, which at a
            // three pixel cell left two of every three pixels partly dimmed in both axes. The
            // row profile then came out almost uniform and the grid measured 0.3% on screen,
            // i.e. it was not there. This is a step, and it is the point of difference against
            // the tube: a panel's gap is a hard black line, a tube's scanline is a soft cosine.
            // The row gap leads, the column gap is lighter, the way a panel actually looked.
            float gapY = step(fract(px.y / CELL), 1.0 / CELL);
            float gapX = step(fract(px.x / CELL), 1.0 / CELL);
            // Strictly <= 1. A first version divided the whole thing by its own mean to keep
            // the average brightness, which multiplied every NON-gap pixel in a smooth area by
            // up to 1.22 — so the wallpaper and every midtone ran into the clip and the desktop
            // came out pale and detail-free. That is what a black matrix costs: light. It is
            // paid here rather than borrowed back, because there is no headroom above white to
            // borrow it from.
            float matrix = (1.0 - \(matrixStrength) * structure * gapY)
                         * (1.0 - \(matrixStrength * 0.6) * structure * gapX);

            float3 color = original * tint * matrix;
            // A cool cast and a black floor small enough to be a panel rather than a haze.
            color = mix(color, color * float3(0.985, 0.995, 1.035) + 0.004, intensity);
            // An S-curve on the midtones. This is what stops the picture reading as washed out:
            // a TN head on was clinical and slightly over-contrasted, not soft.
            float3 sc = color * color * (3.0 - 2.0 * color);
            color = mix(color, sc, 0.22 * intensity);

            color = applyVignette(color, uv, uniforms.vignetteIntensity);
            return float4(clamp(color, 0.0, 1.0), sampleSourceAlpha(source, s, in.texCoord));
        }
        """
    }

    /// The tube of the Windows 95 and Mac OS 9 years, at `pitch` screen pixels per scanline.
    ///
    /// Everything that makes a CRT shader unusable is left out: no curvature, no barrel
    /// distortion, no heavy bloom, no convergence error. What is left is what the eye actually
    /// reads as a tube: scanlines on the flat areas, a soft phosphor triad, a little glow on
    /// whites and a warm white point.
    ///
    /// `scanDepth` is peak-to-trough and the line is MEAN-PRESERVING, so the raster costs no
    /// average brightness at all. That matters: an earlier version answered "too bright" with a
    /// flat 14% multiply plus a 1.12 gamma push, which is a grey filter over the whole desktop,
    /// text included. Brightness is taken off the top end only, where a tube really did run out
    /// of beam current, and the midtones that carry the antialiasing of small type are left
    /// exactly where they were.
    /// A single-colour screen: the picture's own brightness from `bg` to `fg`, a soft glow on what
    /// is brightest, and on a CRT a light raster. No blur and no mask, so it is as readable as
    /// the original picture. A plasma panel has no scan lines.
    private static func monoScreen(fg: (Double, Double, Double), bg: (Double, Double, Double), scanlines: Bool) -> String {
        """
        fragment float4 fragment_main(
            VertexOut in [[stage_in]],
            constant Uniforms& uniforms [[buffer(0)]],
            texture2d<float> source [[texture(0)]],
            sampler s [[sampler(0)]]
        ) {
            float2 uv = in.texCoord;
            float intensity = uniforms.intensity;
            float3 original = source.sample(s, uv).rgb;
            float luma = dot(original, float3(0.299, 0.587, 0.114));
            float3 fg = float3(\(fg.0), \(fg.1), \(fg.2));
            float3 color = mix(float3(\(bg.0), \(bg.1), \(bg.2)), fg, luma);
            color += fg * smoothstep(0.5, 1.0, luma) * 0.10;
            \(scanlines ? "color *= 1.0 - 0.15 * intensity + 0.15 * intensity * sin(uv.y * uniforms.sourceSize.y * M_PI_F);" : "")
            color = mix(original, clamp(color, 0.0, 1.0), intensity);
            color = applyVignette(color, uv, uniforms.vignetteIntensity);
            return float4(color, sampleSourceAlpha(source, s, in.texCoord));
        }
        """
    }

    private static func crtReadable(_ pitch: Int, _ scanDepth: Double = 0.30) -> String {
        return """
        fragment float4 fragment_main(
            VertexOut in [[stage_in]],
            constant Uniforms& uniforms [[buffer(0)]],
            texture2d<float> source [[texture(0)]],
            sampler s [[sampler(0)]]
        ) {
            float2 uv = in.texCoord;
            float intensity = uniforms.intensity;
            float3 original = source.sample(s, uv).rgb;

        \(detailGate(scanDepth))

            const float PITCH = \(pitch).0;
            float2 px = uv * uniforms.outputSize.xy;
            float structure = intensity * flat;

            // Three screen pixels is the floor and the reason PITCH is three. At two the cosine
            // is sampled at the Nyquist limit, consecutive rows land on almost the same phase
            // and the modulation cancels: measured, deepening an 18% line to 34% made it
            // FAINTER on screen, 3.8% down to 3.2%, while costing six percent brightness. A
            // scanline you cannot resolve is not a subtle scanline, it is a grey filter.
            float wave = 0.5 + 0.5 * cos(6.28318530718 * px.y / PITCH);
            // Strictly <= 1, for the same reason the panel's matrix is: a scanline centred on
            // 1.0 lifts every other row above white, which clips on anything bright and turns
            // a raster into a wash.
            float scan = 1.0 - \(scanDepth) * (1.0 - wave) * structure;

            // The phosphor triad, turned right down and gated with everything else. At three
            // screen pixels there is one pixel per channel, so anything stronger stops being a
            // mask and becomes a colour cast: at 0.30 this rendered the whole desktop green.
            float3 mask = crtPhosphorMask(px.x * (3.0 / PITCH), 0.08 * structure);

            // Whites glow a little, the way a phosphor spills into its neighbours. Only the
            // brightest areas, so the glow lands on text and window chrome, not everywhere.
            float lum = dot(original, float3(0.299, 0.587, 0.114));
            // The glow carries the warmth, not the white point. See below.
            float glow = smoothstep(0.80, 1.0, lum) * 0.05 * intensity;

            float3 color = original * scan * mask + glow * float3(1.0, 0.90, 0.76);
            // A whisper of a warm point, and no more. The previous 1.045/1.0/0.945 was a ten
            // percent spread between red and blue, which turns every white page cream and every
            // black glyph on it brown — measured on a text specimen, that is what "hard to
            // read" actually looked like, not the contrast, which never fell below 13:1. It is
            // also poor history: a consumer tube was usually set near 9300K, i.e. BLUER than
            // D65, and the warm cliche comes from aged phosphor and from amber monitors. The
            // warmth belongs in the bloom, where a phosphor really is warm, and the bloom only
            // touches the top of the range.
            color *= mix(float3(1.0), float3(1.012, 1.0, 0.988), intensity);
            // A gentle S-curve. This is where the old version's 1.12 gamma push earned its
            // keep: it darkened the antialiasing greys around a glyph and so kept the strokes
            // defined. A gamma push does that by darkening EVERYTHING, which is the grey
            // filter. An S-curve darkens the dark side of an edge and lightens the light side,
            // so the strokes come back and the page does not go down with them.
            float3 crtS = clamp(color, 0.0, 1.0);
            crtS = crtS * crtS * (3.0 - 2.0 * crtS);
            color = mix(color, crtS, 0.18 * intensity);

            // Highlight rolloff instead of a flat dim. A tube ran out of beam current at the top
            // of its range, so its whites compressed; it did not draw the whole picture darker.
            // Small, because the scanline already takes brightness off the flat areas; the
            // midtones stay put, and those are what give a 9pt glyph its stroke weight.
            color -= 0.06 * smoothstep(0.7, 1.0, color) * intensity;

            color = applyVignette(color, uv, uniforms.vignetteIntensity);
            return float4(clamp(color, 0.0, 1.0), sampleSourceAlpha(source, s, in.texCoord));
        }
        """
    }

    private static let lcd3xShader = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 outputSize = uniforms.outputSize.xy;
        float intensity = uniforms.intensity;
        float3 original = source.sample(s, uv).rgb;

        float PI = 3.14159265;
        float2 pixelPos = uv * outputSize;

        // Horizontal RGB subpixel stripes via phase-offset sines
        float omegaX = PI * 2.0 * pixelPos.x;
        float brighten_lcd = 1.5;
        float r_factor = (brighten_lcd + sin(omegaX + PI / 2.0)) / (brighten_lcd + 1.0);
        float g_factor = (brighten_lcd + sin(omegaX + PI / 2.0 - 2.0 * PI / 3.0)) / (brighten_lcd + 1.0);
        float b_factor = (brighten_lcd + sin(omegaX + PI / 2.0 - 4.0 * PI / 3.0)) / (brighten_lcd + 1.0);

        // Vertical scanline darkening between pixel rows
        float brighten_scanlines = 12.0;
        float omegaY = PI * 2.0 * pixelPos.y;
        float y_factor = (brighten_scanlines + sin(omegaY)) / (brighten_scanlines + 1.0);

        float3 lcd = original * float3(r_factor, g_factor, b_factor) * y_factor;

        float3 color = mix(original, clamp(lcd, 0.0, 1.0), intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);

        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - zfast LCD — pixel grid with border darkening (GPLv2, Greg Hogan)

    private static let zfastLcdShader = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 outputSize = uniforms.outputSize.xy;
        float intensity = uniforms.intensity;
        float3 original = source.sample(s, uv).rgb;

        float2 pixelPos = uv * outputSize;
        float2 pixelCenter = floor(pixelPos) + 0.5;
        float2 dist = abs(pixelPos - pixelCenter);

        // Border darkening polynomial: creates dark grid lines between pixels
        float BORDERMULT = 14.0;
        float borderX = dist.x * dist.x * (1.0 - 2.7 * dist.x * dist.x) * BORDERMULT;
        float borderY = dist.y * dist.y * (1.0 - 2.7 * dist.y * dist.y) * BORDERMULT;
        float border = 1.0 - clamp(borderX + borderY, 0.0, 0.6);

        // Subtle RGB subpixel tinting
        float subCol = fmod(pixelPos.x, 3.0);
        float3 subpixelMask = float3(0.9);
        if (subCol < 1.0) {
            subpixelMask = float3(1.0, 0.85, 0.85);
        } else if (subCol < 2.0) {
            subpixelMask = float3(0.85, 1.0, 0.85);
        } else {
            subpixelMask = float3(0.85, 0.85, 1.0);
        }

        // Slight backlight glow
        float3 lcd = original * subpixelMask * border;
        lcd += float3(0.015, 0.015, 0.02);

        float3 color = mix(original, clamp(lcd, 0.0, 1.0), intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);

        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - Game Boy

    private static let gameboyShader = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 outputSize = uniforms.outputSize.xy;
        float intensity = uniforms.intensity;

        float3 original = source.sample(s, uv).rgb;
        float luma = dot(original, float3(0.299, 0.587, 0.114));

        // The DMG's four shades as SameBoy measured them (#081810 #396139 #84a563 #c6de8c)
        float3 c0 = float3(0.031, 0.094, 0.063);   // darkest
        float3 c1 = float3(0.224, 0.380, 0.224);   // dark
        float3 c2 = float3(0.518, 0.647, 0.388);   // light
        float3 c3 = float3(0.776, 0.871, 0.549);   // lightest

        // Quantize to 4 shades with hard steps
        float3 result;
        float q = floor(luma * 3.999);
        if (q < 1.0) {
            result = c0;
        } else if (q < 2.0) {
            result = c1;
        } else if (q < 3.0) {
            result = c2;
        } else {
            result = c3;
        }

        // LCD pixel grid
        float2 pixelPos = uv * outputSize / 4.0;
        float gx = smoothstep(0.0, 0.12, fract(pixelPos.x))
                  * smoothstep(1.0, 0.88, fract(pixelPos.x));
        float gy = smoothstep(0.0, 0.12, fract(pixelPos.y))
                  * smoothstep(1.0, 0.88, fract(pixelPos.y));
        float grid = gx * gy;
        result *= 0.6 + 0.4 * grid;

        // LCD response ghosting (slight blur)
        float3 blurred = source.sample(s, uv + float2(0.0015, 0)).rgb * 0.15
                       + source.sample(s, uv - float2(0.0015, 0)).rgb * 0.15
                       + original * 0.7;
        float blurLuma = dot(blurred, float3(0.299, 0.587, 0.114));
        result = mix(result, result * (0.85 + 0.15 * blurLuma), 0.3);

        // Subtle backlight unevenness
        float backlight = 1.0 - length(uv - 0.5) * 0.15;
        result *= backlight;

        result = mix(original, result, intensity);
        result = applyVignette(result, uv, uniforms.vignetteIntensity);

        return float4(result, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - B&W Film — classic film grain look

    private static let bwFilmShader = """
    float rand_bw(float2 co) {
        return fract(sin(dot(co, float2(12.9898, 78.233))) * 43758.5453);
    }

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float intensity = uniforms.intensity;
        float time = float(uniforms.frameCount) / 60.0;

        float3 original = source.sample(s, uv).rgb;

        // Luminance with slight warm bias
        float luma = dot(original, float3(0.299, 0.587, 0.114));

        // Slight contrast curve (S-curve)
        float contrast = luma * luma * (3.0 - 2.0 * luma);
        luma = mix(luma, contrast, 0.3);

        // Film grain
        float grain = (rand_bw(uv * 500.0 + time) - 0.5) * 0.08 * intensity;
        luma += grain;

        float3 bw = float3(luma);

        bw = mix(original, bw, intensity);
        bw = applyVignette(bw, uv, uniforms.vignetteIntensity);

        return float4(clamp(bw, 0.0, 1.0), sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - B&W Noir — high contrast, deep blacks, slight vignette

    private static let bwNoirShader = """
    float rand_noir(float2 co) {
        return fract(sin(dot(co, float2(12.9898, 78.233))) * 43758.5453);
    }

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float intensity = uniforms.intensity;
        float time = float(uniforms.frameCount) / 60.0;

        float3 original = source.sample(s, uv).rgb;

        float luma = dot(original, float3(0.299, 0.587, 0.114));

        // High contrast S-curve
        float t = clamp(luma, 0.0, 1.0);
        float noir = t * t * t * (t * (t * 6.0 - 15.0) + 10.0);

        // Crush blacks slightly
        noir = max(noir - 0.05, 0.0) * (1.0 / 0.95);

        // Subtle warm tone in highlights, cool in shadows
        float3 color;
        color.r = noir * 1.02;
        color.g = noir;
        color.b = noir * 0.98;

        // Very subtle vignette (only edges, not oval)
        float2 d = abs(uv - 0.5) * 2.0;
        float edge = max(d.x, d.y);
        float vignette = 1.0 - smoothstep(0.8, 1.0, edge) * 0.2;
        color *= vignette;

        // Film grain
        float grain = (rand_noir(uv * 400.0 + time) - 0.5) * 0.05 * intensity;
        color += grain;

        color = mix(original, clamp(color, 0.0, 1.0), intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);

        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - S-VHS — heavily degraded tape look

    private static let sVhsShader = """
    float rand_sv(float2 co) {
        return fract(sin(dot(co, float2(12.9898, 78.233))) * 43758.5453);
    }

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float time = float(uniforms.frameCount) / 60.0;
        float2 texSize = uniforms.sourceSize.xy;
        float intensity = uniforms.intensity;

        float3 original = source.sample(s, uv).rgb;

        // Heavy tracking jitter
        float jitter = rand_sv(float2(floor(uv.y * texSize.y * 0.5), time)) * 0.006 - 0.003;
        uv.x += jitter * intensity;

        // Frequent glitch bands
        float band = step(0.95, rand_sv(float2(floor(time * 5.0), floor(uv.y * 15.0))));
        uv.x += band * (rand_sv(float2(time, uv.y)) * 0.04 - 0.02) * intensity;

        // Tape dropout — horizontal white streaks
        float dropout = step(0.997, rand_sv(float2(floor(uv.y * texSize.y), floor(time * 10.0))));
        float dropoutStrength = dropout * rand_sv(float2(uv.x, time)) * intensity;

        // Heavy head-switching noise at bottom
        float headSwitch = smoothstep(0.94, 1.0, uv.y);
        uv.x += headSwitch * sin(time * 40.0 + uv.y * 120.0) * 0.04 * intensity;

        // Strong color bleed — wide chroma spread
        float spread = 0.006 * intensity;
        float r = source.sample(s, uv + float2(spread, 0)).r;
        float g = source.sample(s, uv).g;
        float b = source.sample(s, uv - float2(spread * 0.8, 0)).b;
        float3 color = float3(r, g, b);

        // Apply dropout
        color = mix(color, float3(0.9), dropoutStrength);

        // Heavy noise
        float noise = (rand_sv(float2(uv.x * time * 2.0, uv.y * time * 2.0)) - 0.5) * 0.12 * intensity;
        color += noise;

        // Scanlines
        float scanline = 1.0 - 0.12 * intensity + 0.12 * intensity * sin(uv.y * texSize.y * M_PI_F * 0.5);
        color *= scanline;

        // Strong desaturation
        float luma = dot(color, float3(0.299, 0.587, 0.114));
        color = mix(color, float3(luma), 0.3 * intensity);

        // Horizontal blur (soft image)
        float3 blurred = source.sample(s, uv + float2(0.002, 0)).rgb * 0.2
                       + source.sample(s, uv - float2(0.002, 0)).rgb * 0.2
                       + source.sample(s, uv + float2(0.001, 0)).rgb * 0.15
                       + source.sample(s, uv - float2(0.001, 0)).rgb * 0.15
                       + color * 0.3;
        color = mix(color, blurred, 0.5 * intensity);

        color *= 1.0 - headSwitch * 0.6 * intensity;

        color = mix(original, clamp(color, 0.0, 1.0), intensity);
        color = applyVignette(color, in.texCoord, uniforms.vignetteIntensity);

        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - NTSC — composite video artifacts

    private static let ntscShader = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 texSize = uniforms.sourceSize.xy;
        float intensity = uniforms.intensity;
        float time = float(uniforms.frameCount) / 60.0;

        float3 original = source.sample(s, uv).rgb;

        // NTSC composite: encode RGB to YIQ-like signal, then decode with artifacts
        float3 color = original;

        // Dot crawl pattern (3.58 MHz subcarrier)
        float dotCrawl = sin(uv.x * texSize.x * M_PI_F * 2.0 / 3.0 + time * M_PI_F * 2.0) * 0.03 * intensity;
        color.r += dotCrawl;
        color.b -= dotCrawl;

        // Color fringing from chroma bandwidth limit
        float chromaSpread = 0.0025 * intensity;
        float cr = source.sample(s, uv + float2(chromaSpread, 0)).r;
        float cb = source.sample(s, uv - float2(chromaSpread, 0)).b;
        color.r = mix(color.r, cr, 0.5 * intensity);
        color.b = mix(color.b, cb, 0.5 * intensity);

        // Horizontal blur (limited luma bandwidth)
        float3 tap1 = source.sample(s, uv + float2(1.0 / texSize.x, 0)).rgb;
        float3 tap2 = source.sample(s, uv - float2(1.0 / texSize.x, 0)).rgb;
        color = mix(color, (color * 0.6 + tap1 * 0.2 + tap2 * 0.2), 0.4 * intensity);

        // Rainbow artifacts on sharp edges
        float luma = dot(original, float3(0.299, 0.587, 0.114));
        float lumaR = dot(source.sample(s, uv + float2(1.5 / texSize.x, 0)).rgb, float3(0.299, 0.587, 0.114));
        float edgeStr = abs(luma - lumaR);
        float rainbow = sin(uv.x * texSize.x * M_PI_F + time * 3.0) * edgeStr * 0.15 * intensity;
        color.r += rainbow;
        color.g -= rainbow * 0.5;
        color.b += rainbow;

        // Slight vertical softness
        float3 vTap = source.sample(s, uv + float2(0, 0.5 / texSize.y)).rgb;
        color = mix(color, (color * 0.8 + vTap * 0.2), 0.2 * intensity);

        // NTSC warm tint
        color *= float3(1.03, 1.0, 0.97);

        // Scanlines (NTSC = 525 lines)
        float scanline = 1.0 - 0.08 * intensity + 0.08 * intensity * sin(uv.y * 525.0 * M_PI_F);
        color *= scanline;

        color = mix(original, clamp(color, 0.0, 1.0), intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);

        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - VHS Deluxe family — ntsc-rs–inspired composite/VHS artifacts
    // Single-pass GPU approximation of the high-value passes from ntsc-rs
    // (valadaptive/ntsc-rs, MIT/Apache-2.0): head switching, tracking noise, chroma
    // delay + chroma loss, luma ringing, tape edge-wave, composite noise + snow, tape warp.
    // One shared `vhsDeluxeEffect()`; each preset only differs in its parameter weights,
    // mirroring ntsc-rs's stock presets (Semi-Sharp / VHS SP / Moldy Tape) + a Gristle look.

    private static let vhsDeluxeCore = """
    inline float vhsHash(float2 p) {
        p = fract(p * float2(123.34, 456.21));
        p += dot(p, p + 45.32);
        return fract(p.x * p.y);
    }
    inline float3 vhsRgb2yiq(float3 c) {
        return float3(dot(c, float3(0.299, 0.587, 0.114)),
                      dot(c, float3(0.596, -0.274, -0.322)),
                      dot(c, float3(0.211, -0.523, 0.312)));
    }
    inline float3 vhsYiq2rgb(float3 v) {
        return float3(v.x + 0.956 * v.y + 0.621 * v.z,
                      v.x - 0.272 * v.y - 0.647 * v.z,
                      v.x - 1.106 * v.y + 1.703 * v.z);
    }
    // Weights calibrated from ntsc-rs stock presets: pNoise=composite grain (stock ≈ 0.07–0.11,
    // NOT heavy), pHead=head-switch band, pTrack=tracking band, pChromaDelay=chroma delay (px),
    // pSmear=horizontal luma smear, pRing=ringing/edge overshoot, pWobble=vhs edge-wave,
    // pSat=chroma retention (1=full). Snow is ~0 in the stock presets, so it is not applied.
    float3 vhsDeluxeEffect(texture2d<float> source, sampler s, float2 uv, float2 texSize,
                           float time, float intensity, float pNoise, float pHead, float pTrack,
                           float pChromaDelay, float pSmear, float pRing, float pWobble, float pSat) {
        float vpx = 1.0 / 640.0;   // virtual NTSC pixel: artifacts scale to a ~640px signal so smear/
                                   // chroma/wobble stay visible on hi-DPI (native px are sub-perceptual).
        float line = floor(uv.y * texSize.y);
        float lineRand = vhsHash(float2(line, floor(time * 60.0)));

        // tape edge-wave wobble — the dominant "which VHS is this" cue, scaled by pWobble
        // (ntsc-rs vhs_edge_wave ≈ 0.15 NLO / 0.8 Semi-Sharp / 2.1 Dry Basement).
        float wob = sin(uv.y * 14.0 + time * 5.0) * 0.0020
                  + sin(uv.y * 55.0 - time * 2.0) * 0.0008
                  + (lineRand - 0.5) * 0.0012;
        float shift = wob * pWobble;
        // tracking band drifting up — taller/stronger with pTrack
        float band = smoothstep(0.02 + 0.03 * pTrack, 0.0, abs(uv.y - fract(time * 0.08)));
        shift += band * (lineRand - 0.5) * 0.02 * pTrack;
        // head-switch tear confined to the very bottom (~3%)
        float head = smoothstep(0.03, 0.0, uv.y);
        shift += head * (0.008 + (lineRand - 0.5) * 0.010) * pHead;
        uv.x += shift * (0.5 + 0.5 * intensity);

        // ── real single-pass NTSC comb demodulation ────────────────────────────────────────
        // Encode ~17 horizontal taps to a composite signal (luma + chroma modulated on the 3.58 MHz
        // subcarrier), then luma = low-pass(composite), chroma = demod(composite). The residual
        // subcarrier left in luma IS the dot crawl; luma leaking into the chroma band IS the
        // rainbow/cross-colour — authentic NTSC artefacts, not a painted-on pattern.
        float SIGW = 640.0;
        float sx = uv.x * SIGW;
        float sigmaY = mix(0.9, 2.4, clamp(pSmear, 0.0, 1.0));   // luma bandwidth: sharp <-> soft
        float Y = 0.0, I = 0.0, Q = 0.0, wY = 0.0, wC = 0.0;
        for (int t = -8; t <= 8; t++) {
            float p = sx + float(t);
            float3 yq = vhsRgb2yiq(source.sample(s, float2(p / SIGW, uv.y)).rgb);
            float ph = p * 1.5707963 + line * 3.14159265;       // pi/2 per sample, pi per scanline
            float comp = yq.x + yq.y * cos(ph) + yq.z * sin(ph);
            float wy = exp(-float(t * t) / (2.0 * sigmaY * sigmaY));
            float wc = exp(-float(t * t) / 18.0);               // narrower chroma band
            Y += comp * wy; wY += wy;
            I += comp * cos(ph) * wc; Q += comp * sin(ph) * wc; wC += wc;
        }
        Y /= wY; I *= 2.0 / wC; Q *= 2.0 / wC;
        float3 color = vhsYiq2rgb(float3(Y, I * pSat, Q * pSat));   // pChromaDelay unused in this path

        // ringing / edge overshoot
        float3 blur = (source.sample(s, uv - float2(vpx * 2.0, 0.0)).rgb
                     + source.sample(s, uv + float2(vpx * 2.0, 0.0)).rgb + color) / 3.0;
        color += (color - blur) * pRing * intensity;

        float n = vhsHash(uv * texSize + time * 60.0) - 0.5;
        color += n * (0.035 + band * 0.05 + head * 0.12) * pNoise * intensity;

        float scan = 1.0 - 0.08 * intensity + 0.08 * intensity * sin(uv.y * texSize.y * M_PI_F);
        color *= scan;
        color *= float3(1.02, 1.0, 0.97);
        return clamp(color, 0.0, 1.0);
    }
    """

    /// Thin fragment wrapper: run the shared VHS effect with `params` (the 8 weights) and finish.
    private static func vhsMain(_ params: String) -> String {
        return vhsDeluxeCore + """
        fragment float4 fragment_main(
            VertexOut in [[stage_in]],
            constant Uniforms& uniforms [[buffer(0)]],
            texture2d<float> source [[texture(0)]],
            sampler s [[sampler(0)]]
        ) {
            float2 uv = in.texCoord;
            float in_t = uniforms.intensity;
            float3 original = source.sample(s, uv).rgb;
            float3 color = vhsDeluxeEffect(source, s, uv, uniforms.sourceSize.xy,
                float(uniforms.frameCount) / 60.0, in_t, \(params));
            color = mix(original, color, in_t);
            color = applyVignette(color, in.texCoord, uniforms.vignetteIntensity);
            return float4(color, sampleSourceAlpha(source, s, in.texCoord));
        }
        """
    }

    //                                 noise head track  —   lumaBW ring  wob   chroma  (real NTSC comb demod)
    private static let nloVhsSpShader = vhsMain("0.8, 0.9, 0.8, 0.0, 0.60, 0.2, 0.10, 1.15") // NLO VHS SP

    // MARK: - CRT EasyMode — clean, sharp mask + brightness-scaled scanlines (RetroArch, GPL-2.0)
    // A crisp CRT to complement the soft/glowy ones: soft phosphor mask + scanlines whose
    // beam widens with luma, plus a brightness boost to offset mask/scanline darkening.

    private static let crtEasymodeShader = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 texSize = uniforms.sourceSize.xy;
        float intensity = uniforms.intensity;
        float3 original = source.sample(s, uv).rgb;
        float3 color = original;

        // Scanline: the beam gets fatter where the image is bright (classic EasyMode look).
        float luma = dot(color, float3(0.299, 0.587, 0.114));
        float f = fract(uv.y * texSize.y);
        float dist = abs(f - 0.5) * 2.0;                 // 0 at line centre → 1 at the gap
        float beam = mix(1.2, 2.8, luma);                // min..max beam width by brightness
        float scan = exp(-pow(dist, beam) * 2.2);
        color *= mix(1.0, scan, 0.55 * intensity);

        // Soft phosphor-triad mask (shared header helper).
        color *= crtPhosphorMask(uv.x * texSize.x * 3.0, 0.55 * intensity);

        // Brightness compensation so the masked image doesn't go dim.
        color *= mix(1.0, 1.35, intensity);

        color = clamp(color, 0.0, 1.0);
        color = mix(original, color, intensity);
        color = applyVignette(color, in.texCoord, uniforms.vignetteIntensity);
        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - PAL — cross-color and Hanover bars

    private static let palShader = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 texSize = uniforms.sourceSize.xy;
        float intensity = uniforms.intensity;
        float time = float(uniforms.frameCount) / 60.0;

        float3 original = source.sample(s, uv).rgb;
        float3 color = original;

        // PAL subcarrier (4.43 MHz equivalent pattern)
        float subcarrier = sin(uv.x * texSize.x * M_PI_F * 2.0 / 4.0 + uv.y * texSize.y * M_PI_F);

        // Cross-color artifacts
        float luma = dot(original, float3(0.299, 0.587, 0.114));
        float lumaNext = dot(source.sample(s, uv + float2(1.0 / texSize.x, 0)).rgb, float3(0.299, 0.587, 0.114));
        float edge = abs(luma - lumaNext);
        float crossColor = subcarrier * edge * 0.2 * intensity;
        color.r += crossColor;
        color.b -= crossColor;

        // Hanover bars — alternating line color phase
        float line = floor(uv.y * texSize.y);
        float hanover = sin(line * M_PI_F) * 0.02 * intensity;
        color.r += hanover;
        color.g -= hanover * 0.5;

        // Chroma blur (PAL has wider chroma bandwidth than NTSC but still limited)
        float chromaSpread = 0.002 * intensity;
        float cr = source.sample(s, uv + float2(chromaSpread, 0)).r;
        float cb = source.sample(s, uv - float2(chromaSpread, 0)).b;
        color.r = mix(color.r, cr, 0.4 * intensity);
        color.b = mix(color.b, cb, 0.4 * intensity);

        // Horizontal blur
        float3 tap1 = source.sample(s, uv + float2(1.0 / texSize.x, 0)).rgb;
        float3 tap2 = source.sample(s, uv - float2(1.0 / texSize.x, 0)).rgb;
        color = mix(color, (color * 0.65 + tap1 * 0.175 + tap2 * 0.175), 0.35 * intensity);

        // PAL cool tint (European phosphors)
        color *= float3(0.98, 1.0, 1.03);

        // Scanlines (PAL = 625 lines)
        float scanline = 1.0 - 0.07 * intensity + 0.07 * intensity * sin(uv.y * 625.0 * M_PI_F);
        color *= scanline;

        color = mix(original, clamp(color, 0.0, 1.0), intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);

        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - Amber Monitor — warm amber phosphor terminal

    private static let amberMonitorShader = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 texSize = uniforms.sourceSize.xy;
        float intensity = uniforms.intensity;

        float3 original = source.sample(s, uv).rgb;
        float luma = dot(original, float3(0.299, 0.587, 0.114));

        // P3 amber as on the Hercules monitor (#ffa700), its black a warm #0a0600
        float3 amber = mix(float3(0.039, 0.024, 0.0), float3(1.0, 0.655, 0.0), luma);

        // Phosphor glow — brighter areas bloom slightly
        float glow = smoothstep(0.4, 1.0, luma) * 0.15;
        amber += float3(1.0, 0.8, 0.3) * glow;

        // Scanlines
        float scanline = 1.0 - 0.2 * intensity + 0.2 * intensity * sin(uv.y * texSize.y * M_PI_F);
        amber *= scanline;

        // Slight flicker
        float time = float(uniforms.frameCount) / 60.0;
        amber *= 1.0 - 0.015 * intensity * sin(time * 8.0);

        // CRT phosphor persistence — slight vertical blur
        float3 above = source.sample(s, uv + float2(0, 0.5 / texSize.y)).rgb;
        float lumaAbove = dot(above, float3(0.299, 0.587, 0.114));
        amber += float3(1.0, 0.655, 0.0) * lumaAbove * 0.08 * intensity;

        amber = mix(original, clamp(amber, 0.0, 1.0), intensity);
        amber = applyVignette(amber, uv, uniforms.vignetteIntensity);

        return float4(amber, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - Green Phosphor — classic green terminal (P1 phosphor)

    private static let greenPhosphorShader = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 texSize = uniforms.sourceSize.xy;
        float intensity = uniforms.intensity;

        float3 original = source.sample(s, uv).rgb;
        float luma = dot(original, float3(0.299, 0.587, 0.114));

        // P1 green phosphor
        float3 green = float3(0.2, 1.0, 0.2) * luma;

        // Phosphor afterglow
        float glow = smoothstep(0.3, 1.0, luma) * 0.12;
        green += float3(0.1, 0.6, 0.1) * glow;

        // Scanlines
        float scanline = 1.0 - 0.25 * intensity + 0.25 * intensity * sin(uv.y * texSize.y * M_PI_F);
        green *= scanline;

        // Subtle flicker
        float time = float(uniforms.frameCount) / 60.0;
        green *= 1.0 - 0.01 * intensity * sin(time * 10.0);

        // Phosphor persistence
        float3 above = source.sample(s, uv + float2(0, 0.5 / texSize.y)).rgb;
        float lumaAbove = dot(above, float3(0.299, 0.587, 0.114));
        green += float3(0.15, 0.8, 0.15) * lumaAbove * 0.06 * intensity;

        green = mix(original, clamp(green, 0.0, 1.0), intensity);
        green = applyVignette(green, uv, uniforms.vignetteIntensity);

        return float4(green, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - CRT Aperture — Sony Trinitron aperture grille + bloom

    private static let crtApertureShader = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 texSize = uniforms.sourceSize.xy;
        float2 outputSize = uniforms.outputSize.xy;
        float intensity = uniforms.intensity;

        float3 original = source.sample(s, uv).rgb;
        float3 color = original;

        // Vertical aperture grille (Trinitron-style) — soft phosphor stripes, no hard borders.
        float maskStr = 0.3 * intensity;
        color *= crtPhosphorMask(uv.x * outputSize.x, maskStr);

        // Horizontal scanlines (lighter than shadow mask CRTs)
        float scanStr = 0.12 * intensity;
        float scanline = 1.0 - scanStr + scanStr * sin(uv.y * texSize.y * M_PI_F * 2.0);
        color *= scanline;

        // Bloom — bright areas glow
        float3 blur = source.sample(s, uv + float2(1.5 / texSize.x, 0)).rgb * 0.15
                    + source.sample(s, uv - float2(1.5 / texSize.x, 0)).rgb * 0.15
                    + source.sample(s, uv + float2(0, 1.5 / texSize.y)).rgb * 0.1
                    + source.sample(s, uv - float2(0, 1.5 / texSize.y)).rgb * 0.1
                    + original * 0.5;
        float bloomAmount = smoothstep(0.5, 1.0, dot(blur, float3(0.333))) * 0.2 * intensity;
        color += blur * bloomAmount;

        // Trinitron warm tint
        color *= float3(1.02, 1.0, 0.97);

        color = mix(original, clamp(color, 0.0, 1.0), intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);

        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - Sepia — warm vintage photograph look

    private static let sepiaShader = """
    float rand_sep(float2 co) {
        return fract(sin(dot(co, float2(12.9898, 78.233))) * 43758.5453);
    }

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float intensity = uniforms.intensity;
        float time = float(uniforms.frameCount) / 60.0;

        float3 original = source.sample(s, uv).rgb;
        float luma = dot(original, float3(0.299, 0.587, 0.114));

        // Sepia tone matrix
        float3 sepia;
        sepia.r = luma * 1.1;
        sepia.g = luma * 0.85;
        sepia.b = luma * 0.6;

        // Slight contrast boost
        sepia = (sepia - 0.5) * 1.1 + 0.5;

        // Film grain
        float grain = (rand_sep(uv * 300.0 + time) - 0.5) * 0.06 * intensity;
        sepia += grain;

        // Slight color variation (aged film inconsistency)
        float variation = sin(uv.y * 20.0 + time * 0.5) * 0.02 * intensity;
        sepia.r += variation;
        sepia.b -= variation * 0.5;

        // Corner fade (aged photo edges)
        float2 d = (uv - 0.5) * 2.0;
        float cornerFade = 1.0 - smoothstep(0.7, 1.4, length(d)) * 0.3 * intensity;
        sepia *= cornerFade;

        sepia = mix(original, clamp(sepia, 0.0, 1.0), intensity);
        sepia = applyVignette(sepia, uv, uniforms.vignetteIntensity);

        return float4(sepia, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - CRT Hyllian Glow — phosphor glow with strong scanlines

    private static let crtHyllianGlowShader = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 texSize = uniforms.sourceSize.xy;
        float intensity = uniforms.intensity;
        float3 original = source.sample(s, uv).rgb;

        // Strong scanlines with gaussian profile
        float2 pos = uv * texSize;
        float fp = fract(pos.y);
        float scanWeight = exp2(-8.0 * (fp - 0.5) * (fp - 0.5)) * 0.4 * intensity;
        float scanline = 1.0 - scanWeight;

        float3 color = original * scanline;

        // Phosphor glow (wide blur)
        float3 glow = float3(0);
        for (int dx = -2; dx <= 2; dx++) {
            for (int dy = -2; dy <= 2; dy++) {
                float2 off = float2(float(dx), float(dy)) / texSize;
                glow += source.sample(s, uv + off * 2.0).rgb;
            }
        }
        glow /= 25.0;
        float glowAmount = 0.25 * intensity;
        color += glow * glowAmount;

        // Slight color boost
        float luma = dot(color, float3(0.299, 0.587, 0.114));
        color = mix(float3(luma), color, 1.15);

        color = mix(original, clamp(color, 0.0, 1.0), intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);
        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - NTSC 320px Composite Scanline

    private static let ntsc320pxShader = """
    float rand_ntsc320(float2 co) {
        return fract(sin(dot(co, float2(12.9898, 78.233))) * 43758.5453);
    }

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 texSize = uniforms.sourceSize.xy;
        float intensity = uniforms.intensity;
        float time = float(uniforms.frameCount) / 60.0;
        float3 original = source.sample(s, uv).rgb;

        // Simulate 320px horizontal resolution — quantize + blur
        float hRes = 320.0;
        float2 lowUV = float2(floor(uv.x * hRes + 0.5) / hRes, uv.y);
        float3 color = source.sample(s, lowUV).rgb * 0.5
                      + source.sample(s, lowUV + float2(0.5 / hRes, 0)).rgb * 0.25
                      + source.sample(s, lowUV - float2(0.5 / hRes, 0)).rgb * 0.25;

        // Composite chroma bleed
        float spread = 0.004 * intensity;
        float cr = source.sample(s, uv + float2(spread, 0)).r;
        float cb = source.sample(s, uv - float2(spread, 0)).b;
        color.r = mix(color.r, cr, 0.6 * intensity);
        color.b = mix(color.b, cb, 0.6 * intensity);

        // Dot crawl
        float dotCrawl = sin(uv.x * hRes * M_PI_F * 2.0 / 3.0 + time * M_PI_F * 2.0) * 0.04 * intensity;
        color.r += dotCrawl;
        color.b -= dotCrawl;

        // Strong scanlines (240p)
        float scanStr = 0.3 * intensity;
        float scanline = 1.0 - scanStr + scanStr * sin(uv.y * 240.0 * M_PI_F);
        color *= scanline;

        // Noise
        float noise = (rand_ntsc320(float2(uv.x * time, uv.y * time)) - 0.5) * 0.04 * intensity;
        color += noise;

        // Warm NTSC tint
        color *= float3(1.04, 1.0, 0.96);

        color = mix(original, clamp(color, 0.0, 1.0), intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);
        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - NewPixie CRT — soft warm CRT with subtle curvature

    private static let newpixieCrtShader = """
    float2 curveUV_np(float2 uv, float amount) {
        uv = uv * 2.0 - 1.0;
        float2 offset = abs(uv.yx) / float2(6.0, 4.0) * amount;
        uv = uv + uv * offset * offset;
        uv = uv * 0.5 + 0.5;
        return uv;
    }

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = curveUV_np(in.texCoord, 0.5 * uniforms.intensity);
        float2 texSize = uniforms.sourceSize.xy;
        float intensity = uniforms.intensity;

        if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0)
            return float4(0, 0, 0, sampleSourceAlpha(source, s, in.texCoord));

        float3 original = source.sample(s, uv).rgb;

        // Soft horizontal blur (warm look)
        float3 color = source.sample(s, uv).rgb * 0.4
                      + source.sample(s, uv + float2(1.0 / texSize.x, 0)).rgb * 0.2
                      + source.sample(s, uv - float2(1.0 / texSize.x, 0)).rgb * 0.2
                      + source.sample(s, uv + float2(2.0 / texSize.x, 0)).rgb * 0.1
                      + source.sample(s, uv - float2(2.0 / texSize.x, 0)).rgb * 0.1;

        // Scanlines
        float scanStr = 0.18 * intensity;
        float scanline = 1.0 - scanStr + scanStr * sin(uv.y * texSize.y * M_PI_F);
        color *= scanline;

        // Slight bloom
        float3 bloom = source.sample(s, uv, level(2.0)).rgb;
        color += bloom * 0.08 * intensity;

        // Warm tint
        color *= float3(1.05, 1.0, 0.95);

        // Slight saturation boost
        float luma = dot(color, float3(0.299, 0.587, 0.114));
        color = mix(float3(luma), color, 1.1);

        color = mix(original, clamp(color, 0.0, 1.0), intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);
        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - Sony PVM 2730QM — professional broadcast monitor, sharp aperture grille

    private static let pvm2730Shader = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 texSize = uniforms.sourceSize.xy;
        float2 outputSize = uniforms.outputSize.xy;
        float intensity = uniforms.intensity;
        float3 original = source.sample(s, uv).rgb;

        // Sharp image — minimal blur
        float3 color = original;

        // Fine aperture grille (Trinitron) — soft phosphor stripes, no hard borders.
        color *= crtPhosphorMask(uv.x * outputSize.x, 0.35 * intensity);

        // Tight scanlines (high TVL)
        float scanStr = 0.15 * intensity;
        float scanPos = uv.y * texSize.y;
        float scanline = 1.0 - scanStr * (1.0 - smoothstep(0.35, 0.5, abs(fract(scanPos) - 0.5)));
        color *= scanline;

        // PVM color accuracy — slight saturation boost
        float luma = dot(color, float3(0.299, 0.587, 0.114));
        color = mix(float3(luma), color, 1.2);

        // Slight phosphor bloom on bright areas
        float brightness = dot(original, float3(0.333));
        float bloom = smoothstep(0.6, 1.0, brightness) * 0.08 * intensity;
        color += original * bloom;

        color = mix(original, clamp(color, 0.0, 1.0), intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);
        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - Sony PVM 20L4 — 20" pro monitor, fine slot mask

    private static let pvm20l4Shader = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 texSize = uniforms.sourceSize.xy;
        float2 outputSize = uniforms.outputSize.xy;
        float intensity = uniforms.intensity;
        float3 original = source.sample(s, uv).rgb;
        float3 color = original;

        // Slot mask — soft RGB phosphors with a gentle vertical slot gap (no hard borders).
        float2 pixelPos = uv * outputSize;
        float row = fmod(pixelPos.y, 2.0);
        float3 mask = crtPhosphorMask(pixelPos.x, 0.3 * intensity);
        float slotGap = smoothstep(0.0, 0.3, row) * smoothstep(2.0, 1.7, row);
        mask *= mix(1.0 - 0.18 * intensity, 1.0, slotGap);   // soft row darkening
        color *= mask;

        // Scanlines
        float scanStr = 0.2 * intensity;
        float fp = fract(uv.y * texSize.y);
        float scanline = 1.0 - scanStr * exp2(-4.0 * (fp - 0.5) * (fp - 0.5));
        color *= scanline;

        // Color temperature: slightly cool (20L4 has cooler phosphors)
        color *= float3(0.98, 1.0, 1.03);

        // Saturation boost
        float luma = dot(color, float3(0.299, 0.587, 0.114));
        color = mix(float3(luma), color, 1.15);

        color = mix(original, clamp(color, 0.0, 1.0), intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);
        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - Bang & Olufsen MX8000 — high-end European consumer TV

    private static let boMx8000Shader = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 texSize = uniforms.sourceSize.xy;
        float2 outputSize = uniforms.outputSize.xy;
        float intensity = uniforms.intensity;
        float3 original = source.sample(s, uv).rgb;

        // B&O: clean, refined image with subtle processing
        float3 color = original;

        // Gentle horizontal smoothing (B&O's comb filter)
        float3 tap1 = source.sample(s, uv + float2(0.7 / texSize.x, 0)).rgb;
        float3 tap2 = source.sample(s, uv - float2(0.7 / texSize.x, 0)).rgb;
        color = color * 0.6 + tap1 * 0.2 + tap2 * 0.2;

        // Very subtle shadow mask (high quality tube) — soft phosphors, no hard borders.
        color *= crtPhosphorMask(uv.x * outputSize.x, 0.12 * intensity);

        // Very light scanlines (100Hz set = less visible)
        float scanStr = 0.06 * intensity;
        float scanline = 1.0 - scanStr + scanStr * sin(uv.y * texSize.y * M_PI_F * 2.0);
        color *= scanline;

        // B&O warm European tint
        color *= float3(1.02, 1.005, 0.97);

        // Slight contrast enhancement (B&O picture processing)
        color = (color - 0.5) * (1.0 + 0.08 * intensity) + 0.5;

        // Gentle bloom
        float3 bloom = source.sample(s, uv, level(1.5)).rgb;
        color += bloom * 0.04 * intensity;

        color = mix(original, clamp(color, 0.0, 1.0), intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);
        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - CRT GDV Mini Ultra — curvature + mask + glow

    private static let crtGdvMiniUltraShader = """
    float2 curveUV_gdv(float2 uv, float cx, float cy) {
        uv = uv * 2.0 - 1.0;
        uv *= float2(1.0 + (uv.y * uv.y) * cx, 1.0 + (uv.x * uv.x) * cy);
        return uv * 0.5 + 0.5;
    }

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float intensity = uniforms.intensity;
        float2 uv = curveUV_gdv(in.texCoord, 0.03 * intensity, 0.04 * intensity);
        float2 texSize = uniforms.sourceSize.xy;
        float2 outputSize = uniforms.outputSize.xy;

        if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0)
            return float4(0, 0, 0, sampleSourceAlpha(source, s, in.texCoord));

        float3 original = source.sample(s, uv).rgb;
        float3 color = original;

        // Aperture grille mask — soft phosphor stripes, no hard borders.
        color *= crtPhosphorMask(uv.x * outputSize.x, 0.3 * intensity);

        // Scanlines
        float scanStr = 0.22 * intensity;
        float fp = fract(uv.y * texSize.y);
        float scanline = 1.0 - scanStr * exp2(-6.0 * (fp - 0.5) * (fp - 0.5));
        color *= scanline;

        // Glow / bloom
        float3 glow = float3(0);
        for (int i = -2; i <= 2; i++) {
            float2 off = float2(float(i) * 1.5 / texSize.x, 0);
            glow += source.sample(s, uv + off).rgb;
        }
        glow /= 5.0;
        color += glow * 0.15 * intensity;

        // Corner shadow
        float2 d = abs(uv - 0.5) * 2.0;
        float corner = 1.0 - smoothstep(0.85, 1.05, length(d)) * 0.5;
        color *= corner;

        color = mix(original, clamp(color, 0.0, 1.0), intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);
        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - CurvatureX 0.01 — very subtle barrel distortion only

    private static let curvatureXShader = """
    float2 curveUV_cx(float2 uv, float amount) {
        uv = uv * 2.0 - 1.0;
        uv *= 1.0 + float2(amount * uv.y * uv.y, amount * uv.x * uv.x);
        return uv * 0.5 + 0.5;
    }

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float intensity = uniforms.intensity;
        float2 uv = curveUV_cx(in.texCoord, 0.01 * intensity);

        if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0)
            return float4(0, 0, 0, sampleSourceAlpha(source, s, in.texCoord));

        float3 color = source.sample(s, uv).rgb;

        // Minimal scanlines
        float scanStr = 0.05 * intensity;
        float scanline = 1.0 - scanStr + scanStr * sin(uv.y * uniforms.sourceSize.y * M_PI_F);
        color *= scanline;

        color = applyVignette(color, uv, uniforms.vignetteIntensity);
        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - NewPixie — soft pixelation with warm color processing

    private static let newpixieShader = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 texSize = uniforms.sourceSize.xy;
        float intensity = uniforms.intensity;
        float3 original = source.sample(s, uv).rgb;

        // Soft multi-tap horizontal blur
        float3 color = source.sample(s, uv).rgb * 0.3
                      + source.sample(s, uv + float2(1.0 / texSize.x, 0)).rgb * 0.175
                      + source.sample(s, uv - float2(1.0 / texSize.x, 0)).rgb * 0.175
                      + source.sample(s, uv + float2(2.0 / texSize.x, 0)).rgb * 0.1
                      + source.sample(s, uv - float2(2.0 / texSize.x, 0)).rgb * 0.1
                      + source.sample(s, uv + float2(0, 1.0 / texSize.y)).rgb * 0.075
                      + source.sample(s, uv - float2(0, 1.0 / texSize.y)).rgb * 0.075;

        // Warm color shift
        color *= float3(1.06, 1.01, 0.93);

        // Gentle contrast boost
        color = (color - 0.5) * 1.08 + 0.5;

        // Saturation boost
        float luma = dot(color, float3(0.299, 0.587, 0.114));
        color = mix(float3(luma), color, 1.15);

        // Subtle bloom
        float3 bloom = source.sample(s, uv, level(2.0)).rgb;
        color += bloom * 0.06 * intensity;

        color = mix(original, clamp(color, 0.0, 1.0), intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);
        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - Mini Ultra Trinitron — ultra-fine aperture grille

    private static let miniUltraTrinitronShader = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 texSize = uniforms.sourceSize.xy;
        float2 outputSize = uniforms.outputSize.xy;
        float intensity = uniforms.intensity;
        float3 original = source.sample(s, uv).rgb;
        float3 color = original;

        // Ultra-fine Trinitron stripes — soft phosphors, no hard borders.
        color *= crtPhosphorMask(uv.x * outputSize.x, 0.4 * intensity);

        // Light scanlines (high TVL = less visible)
        float scanStr = 0.1 * intensity;
        float scanPos = uv.y * texSize.y;
        float scanline = 1.0 - scanStr * (1.0 - smoothstep(0.3, 0.5, abs(fract(scanPos) - 0.5)));
        color *= scanline;

        // Phosphor bloom
        float brightness = dot(original, float3(0.333));
        float bloom = smoothstep(0.5, 1.0, brightness) * 0.1 * intensity;
        color += original * bloom;

        // Trinitron neutral-warm tone
        color *= float3(1.01, 1.0, 0.99);

        // Slight saturation enhancement
        float luma = dot(color, float3(0.299, 0.587, 0.114));
        color = mix(float3(luma), color, 1.12);

        color = mix(original, clamp(color, 0.0, 1.0), intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);
        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - Macintosh Classic — 1-bit B&W, 512×342 pixel grid, warm phosphor

    private static let macClassicShader = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 texSize = uniforms.sourceSize.xy;
        float intensity = uniforms.intensity;
        float time = float(uniforms.frameCount) / 60.0;

        float3 original = source.sample(s, uv).rgb;

        // Subtle barrel distortion on UV
        float2 cuv = uv * 2.0 - 1.0;
        float r2 = dot(cuv, cuv);
        float2 distUV = uv + cuv * r2 * 0.008 * intensity;
        float3 sampled = source.sample(s, distUV).rgb;

        // Convert to luminance — warm white phosphor like a compact Mac
        float luma = dot(sampled, float3(0.299, 0.587, 0.114));

        // Crisp contrast for sharp Mac text
        luma = clamp((luma - 0.5) * 1.5 + 0.5, 0.0, 1.0);

        // Classic Mac warm phosphor: beige paper, dark ink
        float3 paper = float3(0.93, 0.90, 0.82);
        float3 ink   = float3(0.06, 0.05, 0.04);
        float3 color = mix(ink, paper, luma);

        // Faint pixel grid overlay
        float2 pixFrac = fract(distUV * texSize);
        float gridX = smoothstep(0.0, 0.06, pixFrac.x) * smoothstep(0.0, 0.06, 1.0 - pixFrac.x);
        float gridY = smoothstep(0.0, 0.06, pixFrac.y) * smoothstep(0.0, 0.06, 1.0 - pixFrac.y);
        color *= mix(0.95, 1.0, gridX * gridY * intensity);

        // Subtle scanlines — not heavy, just enough to hint at CRT
        float scanline = sin(distUV.y * texSize.y * M_PI_F) * 0.5 + 0.5;
        color *= mix(1.0, scanline, 0.12 * intensity);

        // Phosphor glow on bright areas
        float glow = smoothstep(0.5, 1.0, luma) * 0.08;
        color += float3(1.0, 0.95, 0.88) * glow * intensity;

        // Edge curvature darkening
        float curveDark = 1.0 - r2 * 0.04 * intensity;
        color *= curveDark;

        // Very subtle CRT flicker
        color *= 1.0 + sin(time * 4.0) * 0.003 * intensity;

        color = mix(original, clamp(color, 0.0, 1.0), intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);
        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - Apple II — green/amber phosphor with lo-res color bleed

    private static let appleIIShader = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 texSize = uniforms.sourceSize.xy;
        float intensity = uniforms.intensity;
        float time = float(uniforms.frameCount) / 60.0;

        float3 original = source.sample(s, uv).rgb;

        // Per-channel chromatic aberration — NTSC artifact coloring
        float ca = 0.0008 * intensity;
        float r = source.sample(s, uv + float2(ca, 0)).r;
        float g = source.sample(s, uv).g;
        float b = source.sample(s, uv - float2(ca, 0)).b;
        float3 sampled = float3(r, g, b);

        // 3-tap horizontal softness — simulates NTSC bandwidth
        float bleed = 1.0 / texSize.x;
        float3 left  = source.sample(s, uv + float2(-bleed, 0)).rgb;
        float3 right = source.sample(s, uv + float2( bleed, 0)).rgb;
        float3 color = sampled * 0.6 + left * 0.2 + right * 0.2;

        // Convert to yellow-green phosphor
        float luma = dot(color, float3(0.299, 0.587, 0.114));
        float3 phosphor = float3(luma * 0.25, luma * 1.0, luma * 0.15);

        // Amber warmth in bright areas
        phosphor.r += luma * luma * 0.12;

        // Phosphor glow on bright areas — enhanced bloom on bright chars
        float glow = smoothstep(0.3, 0.9, luma) * 0.14;
        phosphor += float3(0.1, 0.55, 0.08) * glow * intensity;

        // Scanlines
        float scanline = sin(uv.y * texSize.y * M_PI_F) * 0.5 + 0.5;
        phosphor *= mix(1.0, scanline, 0.2 * intensity);

        // Phosphor persistence — slight vertical smear
        float3 above = source.sample(s, uv + float2(0, 0.5 / texSize.y)).rgb;
        float lumaAbove = dot(above, float3(0.299, 0.587, 0.114));
        phosphor += float3(0.12, 0.7, 0.08) * lumaAbove * 0.05 * intensity;

        // CRT flicker
        phosphor *= 1.0 + sin(time * 3.5) * 0.006 * intensity;

        // Edge curvature darkening
        float2 edge = uv * 2.0 - 1.0;
        phosphor *= 1.0 - dot(edge, edge) * 0.05 * intensity;

        phosphor = mix(original, clamp(phosphor, 0.0, 1.0), intensity);
        phosphor = applyVignette(phosphor, uv, uniforms.vignetteIntensity);
        return float4(phosphor, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - Aqua — early Mac OS X glossy Cinema Display look

    private static let aquaShader = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float intensity = uniforms.intensity;
        float2 res = uniforms.outputSize.xy;

        float3 original = source.sample(s, uv).rgb;
        float3 color = original;

        // Saturation boost — Aqua was famously vibrant
        float luma = dot(color, float3(0.299, 0.587, 0.114));
        color = mix(float3(luma), color, 1.35);

        // Slight blue tint in shadows (Apple Cinema Display characteristic)
        color.b += (1.0 - luma) * 0.04;

        // Gentle highlight bloom — the "glossy" Aqua glow
        float3 bloom = float3(0.0);
        float bloomSize = 2.0 / res.x;
        float totalWeight = 0.0;
        for (int i = -3; i <= 3; i++) {
            for (int j = -3; j <= 3; j++) {
                float2 off = float2(float(i), float(j)) * bloomSize;
                float3 ns = source.sample(s, uv + off).rgb;
                float nl = dot(ns, float3(0.299, 0.587, 0.114));
                // Only bloom bright areas (specular highlights, glossy UI elements)
                float w = smoothstep(0.6, 1.0, nl);
                bloom += ns * w;
                totalWeight += w;
            }
        }
        if (totalWeight > 0.0) {
            bloom /= totalWeight;
            float bloomLuma = dot(original, float3(0.299, 0.587, 0.114));
            float bloomAmount = smoothstep(0.5, 0.9, bloomLuma) * 0.15;
            color += bloom * bloomAmount;
        }

        // Subtle backlight bleed — brighter center, slight falloff at edges
        // (characteristic of early LCD Cinema Displays)
        float2 center = uv - 0.5;
        float dist = length(center);
        float backlight = 1.0 - dist * dist * 0.15;
        color *= backlight;

        // Very subtle IPS glow in corners (warm tone)
        float cornerDist = length(max(abs(center) - 0.35, 0.0));
        float ipsGlow = cornerDist * 0.08;
        color += float3(ipsGlow * 0.5, ipsGlow * 0.3, ipsGlow * 0.6);

        // Gamma curve — Cinema Displays had a characteristic gentle S-curve
        color = pow(color, float3(0.95));

        // Slight contrast enhancement
        color = (color - 0.5) * 1.08 + 0.5;

        color = mix(original, clamp(color, 0.0, 1.0), intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);
        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - CRT Royale Lite — phosphor mask + halation bloom + scanlines

    private static let crtRoyaleLiteShader = """
    float royaleScanGauss(float dist) {
        return exp2(-6.0 * dist * dist);
    }

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 texSize = uniforms.sourceSize.xy;
        float intensity = uniforms.intensity;

        float3 original = source.sample(s, uv).rgb;

        // Linear space
        float3 color = pow(original, float3(2.2));

        // Phosphor triad mask — soft RGB stripes, no hard borders.
        color *= crtPhosphorMask(uv.x * texSize.x * 3.0, 0.35 * intensity);

        // Scanlines with brightness-dependent depth
        float scanPos = uv.y * texSize.y;
        float scanFrac = fract(scanPos);
        float scanWeight = royaleScanGauss(scanFrac - 0.5);
        float luma = dot(color, float3(0.2126, 0.7152, 0.0722));
        float scanDepth = mix(0.35, 0.12, clamp(luma * 2.0, 0.0, 1.0));
        color *= mix(1.0, scanWeight, scanDepth * intensity);

        // Halation bloom — bright areas bleed softly
        float3 bloom = float3(0.0);
        for (int i = -3; i <= 3; i++) {
            for (int j = -1; j <= 1; j++) {
                if (i == 0 && j == 0) continue;
                float2 off = float2(float(i), float(j)) / texSize;
                float3 ns = pow(source.sample(s, uv + off * 2.0).rgb, float3(2.2));
                float w = exp(-float(i*i + j*j) * 0.4);
                bloom += ns * w;
            }
        }
        bloom /= 14.0;
        color += bloom * 0.12 * intensity;

        // Back to sRGB
        color = pow(clamp(color, 0.0, 1.0), float3(1.0 / 2.2));

        // Slight barrel curvature darkening
        float2 edge = uv * 2.0 - 1.0;
        color *= 1.0 - dot(edge, edge) * 0.03 * intensity;

        color = mix(original, color, intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);
        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - Trinitron TV — consumer Trinitron slot mask + warm colors

    private static let trinitronTVShader = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 texSize = uniforms.sourceSize.xy;
        float intensity = uniforms.intensity;

        float3 original = source.sample(s, uv).rgb;

        // Slight chromatic aberration — consumer Trinitrons had this
        float ca = 0.0006 * intensity;
        float r = source.sample(s, uv + float2(ca, 0)).r;
        float g = source.sample(s, uv).g;
        float b = source.sample(s, uv - float2(ca, 0)).b;
        float3 color = float3(r, g, b);

        // Aperture grille (Trinitron signature) — soft RGB stripes, no hard borders.
        color *= crtPhosphorMask(uv.x * texSize.x * 3.0, 0.25 * intensity);

        // Scanlines — moderate depth
        float scanline = sin(uv.y * texSize.y * M_PI_F) * 0.5 + 0.5;
        color *= mix(1.0, scanline, 0.18 * intensity);

        // Warm consumer TV color shift
        color *= float3(1.06, 1.0, 0.94);

        // Slight saturation boost (consumer TVs were vivid)
        float luma = dot(color, float3(0.299, 0.587, 0.114));
        color = mix(float3(luma), color, 1.12);

        // Phosphor glow
        float glow = smoothstep(0.5, 1.0, luma) * 0.06;
        color += float3(1.0, 0.95, 0.85) * glow * intensity;

        // Barrel curvature darkening at edges
        float2 edge = uv * 2.0 - 1.0;
        color *= 1.0 - dot(edge, edge) * 0.04 * intensity;

        color = mix(original, clamp(color, 0.0, 1.0), intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);
        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - VCR Tracking — horizontal jitter, tracking lines, head-switch noise

    private static let vcrTrackingShader = """
    float vcrHash(float n) {
        return fract(sin(n) * 43758.5453);
    }

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 texSize = uniforms.sourceSize.xy;
        float intensity = uniforms.intensity;
        float time = float(uniforms.frameCount) / 60.0;

        float3 original = source.sample(s, uv).rgb;

        // Horizontal jitter — random scanline offset
        float lineIdx = floor(uv.y * texSize.y);
        float jitter = (vcrHash(lineIdx + time * 37.0) - 0.5) * 0.003 * intensity;

        // Tracking wave — slow sine wobble
        float trackWave = sin(uv.y * 8.0 + time * 1.5) * 0.001 * intensity;

        float2 distUV = uv + float2(jitter + trackWave, 0);

        // Color separation from bad cable
        float sep = 0.002 * intensity;
        float r = source.sample(s, distUV + float2(sep, 0)).r;
        float g = source.sample(s, distUV).g;
        float b = source.sample(s, distUV - float2(sep, 0)).b;
        float3 color = float3(r, g, b);

        // Tracking line — white horizontal band that scrolls
        float trackY = fract(time * 0.15);
        float trackDist = abs(uv.y - trackY);
        float trackLine = smoothstep(0.02, 0.0, trackDist) * 0.3 * intensity;
        color += trackLine;

        // Head-switch noise at bottom
        float headSwitch = smoothstep(0.92, 0.98, uv.y) * intensity;
        float hsNoise = vcrHash(uv.x * 100.0 + time * 200.0);
        color = mix(color, float3(hsNoise * 0.8), headSwitch * 0.5);
        float hsJitter = (vcrHash(uv.y * 500.0 + time * 100.0) - 0.5) * 0.05;
        color = mix(color, source.sample(s, uv + float2(hsJitter, 0)).rgb, headSwitch * 0.3);

        // Scanlines
        float scanline = sin(uv.y * texSize.y * M_PI_F) * 0.5 + 0.5;
        color *= mix(1.0, scanline, 0.1 * intensity);

        // VHS color degradation — reduce saturation slightly
        float luma = dot(color, float3(0.299, 0.587, 0.114));
        color = mix(float3(luma), color, 0.85);

        // Slight warm shift
        color *= float3(1.02, 1.0, 0.96);

        // Film grain noise
        float grain = (vcrHash(uv.x * texSize.x + uv.y * texSize.y * texSize.x + time * 1000.0) - 0.5) * 0.04 * intensity;
        color += grain;

        color = mix(original, clamp(color, 0.0, 1.0), intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);
        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - Cinema Film — cinematic color grading + grain + halation

    private static let cinemaFilmShader = """
    float filmNoise(float2 uv, float time) {
        return fract(sin(dot(uv + time, float2(12.9898, 78.233))) * 43758.5453);
    }

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 texSize = uniforms.sourceSize.xy;
        float intensity = uniforms.intensity;
        float time = float(uniforms.frameCount) / 60.0;

        float3 original = source.sample(s, uv).rgb;
        float3 color = original;

        // Cinematic color grading — lift shadows to blue, push highlights warm
        float luma = dot(color, float3(0.2126, 0.7152, 0.0722));

        // Shadow lift: cool blue-teal tint
        float3 shadows = float3(0.04, 0.05, 0.08) * (1.0 - luma);
        // Highlight push: warm golden
        float3 highlights = float3(0.06, 0.03, -0.02) * luma;
        color += (shadows + highlights) * intensity;

        // Gentle halation — bright areas softly bloom
        float3 bloom = float3(0.0);
        for (int i = -2; i <= 2; i++) {
            for (int j = -2; j <= 2; j++) {
                if (i == 0 && j == 0) continue;
                float2 off = float2(float(i), float(j)) / texSize * 3.0;
                float3 ns = source.sample(s, uv + off).rgb;
                float nl = dot(ns, float3(0.2126, 0.7152, 0.0722));
                float w = exp(-float(i*i + j*j) * 0.5);
                bloom += ns * w * smoothstep(0.6, 1.0, nl);
            }
        }
        bloom /= 8.0;
        color += bloom * 0.08 * intensity;

        // S-curve contrast (filmic tone)
        color = clamp(color, 0.0, 1.0);
        color = color * color * (3.0 - 2.0 * color);
        color = mix(original, color, 0.4 * intensity);

        // Film grain — per-frame noise
        float grain = (filmNoise(uv * texSize, time) - 0.5) * 0.035 * intensity;
        color += grain;

        // Subtle gate weave — very slight vertical shift
        float weave = sin(time * 2.0) * 0.0003 * intensity;
        float3 weaved = source.sample(s, uv + float2(0, weave)).rgb;
        color = mix(color, weaved, 0.3);

        // Slight desaturation (film stock look)
        float lumaFinal = dot(color, float3(0.2126, 0.7152, 0.0722));
        color = mix(float3(lumaFinal), color, mix(1.0, 0.9, intensity));

        color = mix(original, clamp(color, 0.0, 1.0), intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);
        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - Late Night CRT — warm 90s late-night TV studio look

    private static let lateNightCrtShader = """
    float rand_lncrt(float2 co) {
        return fract(sin(dot(co, float2(12.9898, 78.233))) * 43758.5453);
    }

    float2 curveUV_lncrt(float2 uv, float amount) {
        uv = uv * 2.0 - 1.0;
        float2 offset = abs(uv.yx) / float2(8.0, 5.0) * amount;
        uv = uv + uv * offset * offset;
        return uv * 0.5 + 0.5;
    }

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float intensity = uniforms.intensity;
        float2 uv = curveUV_lncrt(in.texCoord, 0.3 * intensity);
        float2 texSize = uniforms.sourceSize.xy;
        float time = float(uniforms.frameCount) / 60.0;

        if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0)
            return float4(0, 0, 0, sampleSourceAlpha(source, s, in.texCoord));

        float3 original = source.sample(s, uv).rgb;

        // Soft phosphor glow / bloom — average nearby pixels
        float3 bloom = float3(0.0);
        for (int i = -2; i <= 2; i++) {
            for (int j = -2; j <= 2; j++) {
                float2 off = float2(float(i), float(j)) / texSize * 1.5;
                bloom += source.sample(s, uv + off).rgb;
            }
        }
        bloom /= 25.0;
        float3 color = mix(original, bloom, 0.25 * intensity);

        // Warm color temperature — orange/amber push
        color *= float3(1.12, 1.02, 0.88);

        // Subtle scanlines
        float scanStr = 0.12 * intensity;
        float scanline = 1.0 - scanStr + scanStr * sin(uv.y * texSize.y * M_PI_F);
        color *= scanline;

        // Slight saturation boost (studio cameras were vivid)
        float luma = dot(color, float3(0.299, 0.587, 0.114));
        color = mix(float3(luma), color, 1.1);

        // Analog noise — subtle grain
        float noise = (rand_lncrt(uv * texSize + time) - 0.5) * 0.03 * intensity;
        color += noise;

        // Phosphor bloom on bright areas
        float brightness = dot(original, float3(0.333));
        float glowAmt = smoothstep(0.5, 1.0, brightness) * 0.12 * intensity;
        color += bloom * glowAmt;

        // Warm vignette — darker and warmer at edges
        float2 edge = uv * 2.0 - 1.0;
        float edgeDist = dot(edge, edge);
        color *= 1.0 - edgeDist * 0.08 * intensity;
        color += float3(0.02, 0.005, -0.01) * edgeDist * intensity;

        // Very subtle flicker
        color *= 1.0 + sin(time * 5.5) * 0.008 * intensity;

        color = mix(original, clamp(color, 0.0, 1.0), intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);
        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - Newsroom 1987 — broadcast TV newsroom, late 1980s

    private static let newsroom1987Shader = """
    float rand_nr87(float2 co) {
        return fract(sin(dot(co, float2(12.9898, 78.233))) * 43758.5453);
    }

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 texSize = uniforms.sourceSize.xy;
        float2 outputSize = uniforms.outputSize.xy;
        float intensity = uniforms.intensity;
        float time = float(uniforms.frameCount) / 60.0;

        float3 original = source.sample(s, uv).rgb;

        // Edge enhancement / ringing — broadcast cameras sharpened aggressively
        float3 center = original;
        float3 left = source.sample(s, uv - float2(1.0 / texSize.x, 0)).rgb;
        float3 right = source.sample(s, uv + float2(1.0 / texSize.x, 0)).rgb;
        float3 sharp = center + (center - (left + right) * 0.5) * 0.4 * intensity;

        // Horizontal chroma smear — slight color bleed
        float chromaSpread = 0.002 * intensity;
        float cr = source.sample(s, uv + float2(chromaSpread, 0)).r;
        float cb = source.sample(s, uv - float2(chromaSpread * 0.7, 0)).b;
        float3 color = float3(mix(sharp.r, cr, 0.3 * intensity),
                              sharp.g,
                              mix(sharp.b, cb, 0.3 * intensity));

        // Contrast boost — broadcast cameras had punchy images
        color = (color - 0.5) * (1.0 + 0.15 * intensity) + 0.5;

        // Cool/neutral white balance — fluorescent lighting
        color *= float3(0.97, 1.0, 1.04);

        // Interlaced scanlines — visible even-odd line pattern
        float lineNum = floor(uv.y * texSize.y);
        float interlace = fmod(lineNum + floor(time * 30.0), 2.0);
        float scanStr = 0.18 * intensity;
        color *= 1.0 - scanStr * (1.0 - interlace);

        // Phosphor dot pattern (shadow mask) — soft phosphors, no hard borders.
        color *= crtPhosphorMask(uv.x * outputSize.x, 0.15 * intensity);

        // Bottom phosphor aging — lower 15% slightly darker
        float bottomDarken = smoothstep(0.85, 1.0, uv.y) * 0.15 * intensity;
        color *= 1.0 - bottomDarken;

        // Very subtle noise — broadcast noise floor
        float noise = (rand_nr87(uv * texSize + time) - 0.5) * 0.02 * intensity;
        color += noise;

        color = mix(original, clamp(color, 0.0, 1.0), intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);
        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - VHS Tape — well-worn rental tape, heavy degradation

    private static let vhsTapeShader = """
    float rand_vhst(float2 co) {
        return fract(sin(dot(co, float2(12.9898, 78.233))) * 43758.5453);
    }

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float time = float(uniforms.frameCount) / 60.0;
        float2 texSize = uniforms.sourceSize.xy;
        float intensity = uniforms.intensity;

        float3 original = source.sample(s, uv).rgb;

        // Heavy tracking jitter — per-scanline random offset
        float lineIdx = floor(uv.y * texSize.y);
        float jitter = (rand_vhst(float2(lineIdx, time)) - 0.5) * 0.008 * intensity;
        uv.x += jitter;

        // Slow wobble — tape tension variation
        float wobble = sin(uv.y * 3.0 + time * 0.8) * 0.002 * intensity;
        uv.x += wobble;

        // Frequent glitch bands — larger distortions
        float band = step(0.93, rand_vhst(float2(floor(time * 4.0), floor(uv.y * 12.0))));
        float glitchAmt = band * (rand_vhst(float2(time * 2.0, uv.y)) * 0.06 - 0.03) * intensity;
        uv.x += glitchAmt;

        // Occasional large frame glitch — whole sections shift
        float bigGlitch = step(0.985, rand_vhst(float2(floor(time * 2.0), 0.0)));
        float glitchZone = smoothstep(0.0, 0.15, abs(uv.y - rand_vhst(float2(time, 0.5))));
        uv.x += bigGlitch * (1.0 - glitchZone) * 0.08 * intensity;

        // Tape dropout lines — horizontal white/dark streaks
        float dropSeed = floor(uv.y * texSize.y * 0.5);
        float dropout = step(0.994, rand_vhst(float2(dropSeed, floor(time * 8.0))));
        float dropBright = rand_vhst(float2(dropSeed + 1.0, time)) > 0.5 ? 0.9 : 0.05;
        float dropStrength = dropout * intensity;

        // Heavy head-switching noise at bottom
        float headSwitch = smoothstep(0.90, 0.96, uv.y);
        uv.x += headSwitch * sin(time * 50.0 + uv.y * 150.0) * 0.06 * intensity;

        // Strong color bleeding / chroma shift
        float spread = 0.008 * intensity;
        float r = source.sample(s, uv + float2(spread, 0.0005)).r;
        float g = source.sample(s, uv).g;
        float b = source.sample(s, uv - float2(spread * 0.9, 0.0003)).b;
        float3 color = float3(r, g, b);

        // Apply dropout
        color = mix(color, float3(dropBright), dropStrength);

        // Heavy noise — visible snow
        float noise = (rand_vhst(float2(uv.x * time * 3.0, uv.y * time * 3.0)) - 0.5) * 0.15 * intensity;
        color += noise;

        // Horizontal noise bands — rolling bars
        float noiseBand = sin(uv.y * 40.0 + time * 6.0) * 0.04 * intensity;
        noiseBand *= rand_vhst(float2(floor(uv.y * 20.0), floor(time * 3.0)));
        color += noiseBand;

        // Scanlines
        float scanline = 1.0 - 0.1 * intensity + 0.1 * intensity * sin(uv.y * texSize.y * M_PI_F * 0.5);
        color *= scanline;

        // Strong desaturation and contrast loss
        float luma = dot(color, float3(0.299, 0.587, 0.114));
        color = mix(color, float3(luma), 0.35 * intensity);
        color = mix(float3(0.5), color, 1.0 - 0.15 * intensity);

        // Heavy horizontal blur — soft, smeared image
        float3 blurred = source.sample(s, uv + float2(0.003, 0)).rgb * 0.15
                       + source.sample(s, uv - float2(0.003, 0)).rgb * 0.15
                       + source.sample(s, uv + float2(0.0015, 0)).rgb * 0.15
                       + source.sample(s, uv - float2(0.0015, 0)).rgb * 0.15
                       + color * 0.4;
        color = mix(color, blurred, 0.5 * intensity);

        // Head-switch area darkening
        color *= 1.0 - headSwitch * 0.7 * intensity;

        color = mix(original, clamp(color, 0.0, 1.0), intensity);
        color = applyVignette(color, in.texCoord, uniforms.vignetteIntensity);
        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - Terminal Green — classic P1 green phosphor terminal

    private static let terminalGreenShader = """
    float rand_tgrn(float2 co) {
        return fract(sin(dot(co, float2(12.9898, 78.233))) * 43758.5453);
    }

    float2 curveUV_tgrn(float2 uv, float amount) {
        uv = uv * 2.0 - 1.0;
        float2 offset = abs(uv.yx) / float2(6.0, 4.0) * amount;
        uv = uv + uv * offset * offset;
        return uv * 0.5 + 0.5;
    }

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float intensity = uniforms.intensity;
        float2 uv = curveUV_tgrn(in.texCoord, 0.4 * intensity);
        float2 texSize = uniforms.sourceSize.xy;
        float time = float(uniforms.frameCount) / 60.0;

        if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0)
            return float4(0, 0, 0, sampleSourceAlpha(source, s, in.texCoord));

        float3 original = source.sample(s, uv).rgb;

        // Convert to monochrome luminance
        float luma = dot(original, float3(0.299, 0.587, 0.114));

        // Slight contrast boost for terminal crispness
        luma = clamp((luma - 0.5) * 1.3 + 0.5, 0.0, 1.0);

        // Phosphor afterglow / persistence — approximate by sampling nearby with offset
        float3 above = source.sample(s, uv + float2(0, 1.0 / texSize.y)).rgb;
        float lumaAbove = dot(above, float3(0.299, 0.587, 0.114));
        float3 below = source.sample(s, uv - float2(0, 1.0 / texSize.y)).rgb;
        float lumaBelow = dot(below, float3(0.299, 0.587, 0.114));
        // Simulated persistence — trailing glow from adjacent lines
        float persistence = max(lumaAbove, lumaBelow) * 0.15 * intensity;
        luma = max(luma, persistence);

        // Map to green phosphor color (#33FF33 -> 0.2, 1.0, 0.2)
        float3 phosphorColor = float3(0.2, 1.0, 0.2);
        float3 color = phosphorColor * luma;

        // Bright text bloom/glow — bright areas bleed
        float3 bloomSrc = float3(0.0);
        for (int i = -2; i <= 2; i++) {
            for (int j = -1; j <= 1; j++) {
                float2 off = float2(float(i), float(j)) / texSize * 1.5;
                float3 ns = source.sample(s, uv + off).rgb;
                bloomSrc += ns;
            }
        }
        bloomSrc /= 15.0;
        float bloomLuma = dot(bloomSrc, float3(0.299, 0.587, 0.114));
        float bloomAmt = smoothstep(0.3, 0.8, bloomLuma) * 0.2 * intensity;
        color += phosphorColor * bloomAmt;

        // Visible scanlines — strong
        float scanStr = 0.3 * intensity;
        float scanline = 1.0 - scanStr + scanStr * sin(uv.y * texSize.y * M_PI_F);
        color *= scanline;

        // Pixel grid — subtle vertical lines
        float pixelGrid = sin(uv.x * texSize.x * M_PI_F * 2.0) * 0.5 + 0.5;
        color *= mix(1.0, pixelGrid, 0.08 * intensity);

        // Flickering at ~60Hz (subtle)
        float flicker = 1.0 + sin(time * 7.5) * 0.012 * intensity;
        color *= flicker;

        // Subtle noise — CRT noise floor
        float noise = (rand_tgrn(uv * texSize + time) - 0.5) * 0.03 * intensity;
        color += float3(noise * 0.2, noise, noise * 0.2);

        // Edge curvature darkening
        float2 edge = uv * 2.0 - 1.0;
        color *= 1.0 - dot(edge, edge) * 0.06 * intensity;

        color = mix(original, clamp(color, 0.0, 1.0), intensity);
        color = applyVignette(color, uv, uniforms.vignetteIntensity);
        return float4(color, sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - CRT Lite — transparent overlay, no screen capture needed

    private static let crtLiteShader = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 outSize = uniforms.outputSize.xy;
        float intensity = uniforms.intensity;
        float time = float(uniforms.frameCount) / 60.0;

        // CRT overlay — scanlines, phosphor mask, vignette, flicker.
        // Does NOT read source texture — window beneath shows through.

        float alpha = 0.0;

        // --- Scanlines — prominent horizontal dark bands ---
        float scanY = uv.y * outSize.y;
        float scanline = sin(scanY * 3.14159) * 0.5 + 0.5;
        float scanDark = pow(scanline, 1.2) * 0.45 * intensity;
        alpha += scanDark;

        // --- Phosphor / Shadow Mask — aperture grille style ---
        float maskX = fract(uv.x * outSize.x / 3.0);
        float mask = smoothstep(0.0, 0.2, maskX) * smoothstep(1.0, 0.8, maskX);
        float maskDark = (1.0 - mask) * 0.15 * intensity;
        alpha += maskDark;

        // --- Vignette — CRT tube edge darkening ---
        float2 v = uv * (1.0 - uv);
        float vig = v.x * v.y * 15.0;
        float vigAmount = 1.0 - pow(vig, 0.4);
        alpha += vigAmount * 0.22 * intensity;

        // --- Subtle flicker ---
        float flicker = sin(time * 60.0 * 3.14159) * 0.01 * intensity;
        alpha += flicker;

        // --- Corner shadow / tube curvature ---
        float2 centered = uv * 2.0 - 1.0;
        float cornerDist = dot(centered, centered);
        float cornerDark = smoothstep(0.8, 1.6, cornerDist) * 0.35 * intensity;
        alpha += cornerDark;

        alpha = clamp(alpha, 0.0, 0.7);

        // Composite: blend overlay with source (webcam pass-through)
        float4 src = source.sample(s, uv);
        float3 overlayColor = float3(0.0, 0.0, 0.0);
        return float4(mix(src.rgb, overlayColor, alpha), max(src.a, alpha));
    }
    """

    // MARK: - LCD Lite — standard TFT desktop monitor overlay

    private static let lcdLiteShader = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 outSize = uniforms.outputSize.xy;
        float intensity = uniforms.intensity;

        // Standard TFT LCD — RGB stripe subpixels with black matrix grid.
        // No vignette — LCDs have flat, evenly backlit panels.

        float alpha = 0.0;

        // --- Black matrix grid (pixel boundaries) ---
        // Chunkier cell + stronger lines so the LCD screen-door is clearly visible as a
        // semi-transparent overlay (the previous values were almost imperceptible).
        float gridScale = 6.0;

        float gridY = fract(uv.y * outSize.y / gridScale);
        float gridX = fract(uv.x * outSize.x / gridScale);

        // Visible dark lines at pixel edges
        float hLine = (gridY < 0.16 || gridY > 0.84) ? 1.0 : 0.0;
        float vLine = (gridX < 0.16 || gridX > 0.84) ? 1.0 : 0.0;

        float grid = max(hLine, vLine);
        alpha += grid * 0.50 * intensity;

        // --- RGB subpixel columns ---
        float subX = fract(uv.x * outSize.x / gridScale) * 3.0;
        float subCol = floor(subX);
        float subGap = fract(subX);

        // Dark gaps between subpixels
        float subDark = (subGap < 0.16 || subGap > 0.84) ? 1.0 : 0.0;
        alpha += subDark * 0.32 * intensity;

        // Per-channel tinting (subpixel color cast) — stronger for a visible RGB stripe.
        float3 tint = float3(0.0);
        if (subCol < 1.0) {
            tint = float3(0.0, 0.07, 0.07);
        } else if (subCol < 2.0) {
            tint = float3(0.07, 0.0, 0.07);
        } else {
            tint = float3(0.07, 0.07, 0.0);
        }

        alpha = clamp(alpha, 0.0, 0.70);

        // Composite: blend overlay with source (webcam pass-through)
        float4 src = source.sample(s, uv);
        float3 overlayColor = tint * intensity;
        return float4(mix(src.rgb, overlayColor, alpha), max(src.a, alpha));
    }
    """

    // MARK: - LCD Retro Lite — early 2000s cheap TN panel, coarse pixel grid

    private static let lcdRetroLiteShader = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 outSize = uniforms.outputSize.xy;
        float intensity = uniforms.intensity;

        // Early-2000s cheap TN LCD — coarse, chunky pixels with visible
        // black matrix, prominent subpixel gaps, slight backlight clouding.

        float alpha = 0.0;

        // --- Coarse black matrix grid ---
        float gridScale = 6.0;  // bigger cells = chunkier pixels

        float gridY = fract(uv.y * outSize.y / gridScale);
        float gridX = fract(uv.x * outSize.x / gridScale);

        // Thicker, harder grid lines — cheap panels had wide black matrix
        float hLine = (gridY < 0.16 || gridY > 0.84) ? 1.0 : 0.0;
        float vLine = (gridX < 0.16 || gridX > 0.84) ? 1.0 : 0.0;

        float grid = max(hLine, vLine);
        alpha += grid * 0.2 * intensity;

        // --- RGB subpixel columns (tall rectangles) ---
        float cellX = fract(uv.x * outSize.x / gridScale);
        float subX = cellX * 3.0;
        float subCol = floor(subX);
        float subLocal = fract(subX);

        // Wide dark gaps between subpixels — cheap TN panels had visible gaps
        float subDark = (subLocal < 0.15 || subLocal > 0.85) ? 1.0 : 0.0;
        alpha += subDark * 0.15 * intensity;

        // Visible subpixel color fringing
        float3 tint = float3(0.0);
        if (subCol < 1.0) {
            tint = float3(0.0, 0.04, 0.04);
        } else if (subCol < 2.0) {
            tint = float3(0.04, 0.0, 0.04);
        } else {
            tint = float3(0.04, 0.04, 0.0);
        }

        // --- Backlight clouding — uneven brightness patches ---
        float cloud = sin(uv.x * 6.28 * 1.5) * sin(uv.y * 6.28 * 1.0) * 0.02 * intensity;
        alpha += abs(cloud);

        alpha = clamp(alpha, 0.0, 0.35);

        // Composite: blend overlay with source (webcam pass-through)
        float4 src = source.sample(s, uv);
        float3 overlayColor = tint * intensity;
        return float4(mix(src.rgb, overlayColor, alpha), max(src.a, alpha));
    }
    """

    // MARK: - LCD MacBook — glossy early-2000s Apple laptop TFT (permission-free overlay)

    private static let lcdMacBookShader = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 outSize = uniforms.outputSize.xy;
        float intensity = uniforms.intensity;

        // Glossy Apple TFT laptop screen (~2003 PowerBook/early MacBook): fine SHARP
        // RGB subpixels, faint cool fringe, a soft glossy reflection sweep and a gentle
        // edge vignette. Translucent overlay only — never reads the screen (Lite/no perms).

        float alpha = 0.0;
        float3 tint = float3(0.0);

        // Fine sharp RGB subpixel columns (tight gaps, crisp panel)
        float gridScale = 3.0;
        float cellX = fract(uv.x * outSize.x / gridScale);
        float subX = cellX * 3.0;
        float subCol = floor(subX);
        float subLocal = fract(subX);
        float subDark = (subLocal < 0.20 || subLocal > 0.80) ? 1.0 : 0.0;
        alpha += subDark * 0.09 * intensity;
        if (subCol < 1.0)      { tint += float3(0.00, 0.03, 0.04); }
        else if (subCol < 2.0) { tint += float3(0.03, 0.00, 0.04); }
        else                   { tint += float3(0.03, 0.03, 0.00); }

        // Fine horizontal pixel rows
        float rowY = fract(uv.y * outSize.y / gridScale);
        float hLine = (rowY < 0.18) ? 1.0 : 0.0;
        alpha += hLine * 0.05 * intensity;

        // Soft edge vignette (slight darkening toward the bezel)
        float2 d = uv - float2(0.5);
        float vig = clamp(dot(d, d) * 0.7, 0.0, 1.0);
        alpha += vig * 0.10 * intensity;

        // Composite the dark/cool overlay
        float4 src = source.sample(s, uv);
        float a = clamp(alpha, 0.0, 0.4);
        float3 outc = mix(src.rgb, tint * intensity, a);
        float outa = max(src.a, a);

        // Glossy reflection: a broad translucent white sweep across the upper area
        float gloss = smoothstep(0.55, 0.0, uv.y) * smoothstep(0.75, 0.0, abs(uv.x - 0.40));
        float ga = gloss * 0.05 * intensity;
        outc = mix(outc, float3(1.0), ga);
        outa = max(outa, ga);

        return float4(outc, outa);
    }
    """

    // MARK: - Macintosh Glass — a compact Mac's tube glass, nothing else (concept 79)

    /// The glass falls off in two steps: slowly over the outer 22 % of the shorter side, then
    /// steeply over the last 5 %, 27 % darker at an edge and 54 % where two meet; a broad
    /// off-centre sheen of 5 % lies in the upper part. The concept's first values (2 % and 1 %)
    /// could not be seen (Maik, 16 December 2026); Intensity makes it fainter. No raster, tint,
    /// flicker or distortion; the middle of the picture stays as it is. The dither is below one 8-bit step: it keeps these
    /// shallow ramps from showing as bands on white.
    private static let macGlassShader = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 size = uniforms.outputSize.xy;

        float2 edge = min(uv, 1.0 - uv) * size / min(size.x, size.y);
        float2 fall = 0.18 * (1.0 - smoothstep(0.0, 0.05, edge)) + 0.09 * (1.0 - smoothstep(0.0, 0.22, edge));
        float dark = fall.x + fall.y;
        float sheen = 0.05 * (1.0 - smoothstep(0.0, 1.0, length((uv - float2(0.36, 0.0)) / float2(0.75, 0.45))));

        float grain = (fract(sin(dot(floor(uv * size), float2(12.9898, 78.233))) * 43758.5453) - 0.5) / 255.0;
        dark = dark > 0.0 ? max(dark + grain, 0.0) : 0.0;
        sheen = sheen > 0.0 ? max(sheen + grain, 0.0) : 0.0;
        dark *= uniforms.intensity;
        sheen *= uniforms.intensity;

        // Black at `dark`, then white at `sheen`, over whatever lies below: nothing when this is
        // the overlay, the picture itself on the wallpaper.
        float a = 1.0 - (1.0 - dark) * (1.0 - sheen);
        float4 src = source.sample(s, uv);
        float outA = a + src.a * (1.0 - a);
        float3 c = float3(sheen) + src.rgb * src.a * (1.0 - a);
        return outA > 0.0 ? float4(c / outA, outA) : float4(0.0);
    }
    """

    // MARK: - LCD Sharp Lite — fine IPS-style grid, clean and precise

    private static let lcdSharpLiteShader = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 outSize = uniforms.outputSize.xy;
        float intensity = uniforms.intensity;

        // High-quality IPS-style LCD — fine pixel grid, thin black matrix,
        // clean subpixel structure. Dense and precise.

        float alpha = 0.0;

        // --- Fine black matrix grid ---
        float gridScale = 3.0;

        float gridY = fract(uv.y * outSize.y / gridScale);
        float gridX = fract(uv.x * outSize.x / gridScale);

        // Thin but visible grid lines
        float hLine = (gridY < 0.1 || gridY > 0.9) ? 1.0 : 0.0;
        float vLine = (gridX < 0.1 || gridX > 0.9) ? 1.0 : 0.0;

        float grid = max(hLine, vLine);
        alpha += grid * 0.2 * intensity;

        // --- RGB subpixels — narrow gaps ---
        float subX = fract(uv.x * outSize.x / gridScale) * 3.0;
        float subCol = floor(subX);
        float subLocal = fract(subX);

        // Subpixel gaps
        float subDark = (subLocal < 0.08 || subLocal > 0.92) ? 1.0 : 0.0;
        alpha += subDark * 0.12 * intensity;

        // Subtle color cast
        float3 tint = float3(0.0);
        if (subCol < 1.0) {
            tint = float3(0.0, 0.025, 0.025);
        } else if (subCol < 2.0) {
            tint = float3(0.025, 0.0, 0.025);
        } else {
            tint = float3(0.025, 0.025, 0.0);
        }

        alpha = clamp(alpha, 0.0, 0.32);

        // Composite: blend overlay with source (webcam pass-through)
        float4 src = source.sample(s, uv);
        float3 overlayColor = tint * intensity;
        return float4(mix(src.rgb, overlayColor, alpha), max(src.a, alpha));
    }
    """

    // MARK: - LCD Broken Lite — damaged LCD panel with artifacts

    private static let lcdBrokenLiteShader = """
    float rand_lcd(float2 co) {
        return fract(sin(dot(co, float2(12.9898, 78.233))) * 43758.5453);
    }

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 outSize = uniforms.outputSize.xy;
        float intensity = uniforms.intensity;
        float time = float(uniforms.frameCount) / 60.0;

        // Damaged LCD — dead pixel clusters, stuck lines, backlight bleed,
        // pressure marks, flickering columns.

        float alpha = 0.0;
        float3 color = float3(0.0);

        // --- Base pixel grid (still partially visible) ---
        float gridScale = 5.0;
        float gridY = fract(uv.y * outSize.y / gridScale);
        float gridX = fract(uv.x * outSize.x / gridScale);
        float hLine = (gridY < 0.12 || gridY > 0.88) ? 1.0 : 0.0;
        float vLine = (gridX < 0.12 || gridX > 0.88) ? 1.0 : 0.0;
        alpha += max(hLine, vLine) * 0.15 * intensity;

        // --- Dead pixels (tiny individual dots, not big clusters) ---
        float dp1 = smoothstep(0.004, 0.0, length(uv - float2(0.23, 0.41)));
        float dp2 = smoothstep(0.003, 0.0, length(uv - float2(0.67, 0.28)));
        float dp3 = smoothstep(0.005, 0.0, length(uv - float2(0.45, 0.73)));
        float dp4 = smoothstep(0.003, 0.0, length(uv - float2(0.82, 0.55)));
        float dp5 = smoothstep(0.004, 0.0, length(uv - float2(0.14, 0.62)));
        float dp6 = smoothstep(0.003, 0.0, length(uv - float2(0.71, 0.81)));
        float dp7 = smoothstep(0.004, 0.0, length(uv - float2(0.38, 0.19)));
        float deadPixels = (dp1 + dp2 + dp3 + dp4 + dp5 + dp6 + dp7);
        alpha += deadPixels * 0.5 * intensity;

        // --- Stuck bright line (horizontal, near right edge) ---
        float stuckLine1 = smoothstep(0.0015, 0.0, abs(uv.y - 0.38));
        float stuckMask1 = smoothstep(0.6, 0.65, uv.x);  // only right portion
        color += float3(0.0, 0.05, 0.015) * stuckLine1 * stuckMask1 * intensity;
        alpha += stuckLine1 * stuckMask1 * 0.06 * intensity;

        // --- Flickering column (vertical, near right edge, slow) ---
        float flickCol = smoothstep(0.002, 0.0, abs(uv.x - 0.87));
        float flickRate = sin(time * 4.0) * 0.3 + 0.4;  // slow, subtle pulse
        alpha += flickCol * flickRate * 0.2 * intensity;

        // --- Pressure mark (discolored patch from pressing on screen) ---
        float2 pressCenter = float2(0.55, 0.45);
        float pressDist = length((uv - pressCenter) * float2(1.0, 1.4));
        float pressMark = smoothstep(0.12, 0.04, pressDist);
        // Pressure marks create a rainbow-ish discoloration
        float pressPhase = pressDist * 20.0;
        float3 pressColor = float3(
            sin(pressPhase) * 0.5 + 0.5,
            sin(pressPhase + 2.09) * 0.5 + 0.5,
            sin(pressPhase + 4.18) * 0.5 + 0.5
        ) * 0.06 * pressMark * intensity;
        color += pressColor;
        alpha += pressMark * 0.08 * intensity;

        // --- Backlight bleed at edges (brighter, not darker) ---
        float bleedL = smoothstep(0.06, 0.0, uv.x) * 0.15;
        float bleedR = smoothstep(0.94, 1.0, uv.x) * 0.12;
        float bleedB = smoothstep(0.95, 1.0, uv.y) * 0.18;
        float bleedT = smoothstep(0.05, 0.0, uv.y) * 0.1;
        float bleed = (bleedL + bleedR + bleedB + bleedT) * intensity;
        // Backlight bleed is whitish light leaking through
        color += float3(0.08, 0.08, 0.06) * bleed;
        alpha += bleed * 0.3;

        // --- Horizontal banding (uneven backlight) ---
        float band = sin(uv.y * 40.0) * 0.02 * intensity;
        alpha += abs(band);

        alpha = clamp(alpha, 0.0, 0.8);

        // Composite: blend overlay with source (webcam pass-through)
        float4 src = source.sample(s, uv);
        return float4(mix(src.rgb, color, alpha), max(src.a, alpha));
    }
    """

    // MARK: - B&W Film Lite — film grain + vignette overlay

    private static let bwLiteShader = """
    float rand_bw(float2 co) {
        return fract(sin(dot(co, float2(12.9898, 78.233))) * 43758.5453);
    }

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float intensity = uniforms.intensity;
        float time = float(uniforms.frameCount) / 60.0;

        // Light neutral wash — macOS grayscale filter does the real desaturation,
        // this just adds a subtle film-like haze
        float3 neutral = float3(0.35, 0.35, 0.35);
        float washAlpha = 0.12 * intensity;

        // Film grain — random noise overlay
        float grain = rand_bw(uv * 500.0 + time * 10.0);
        float grainDark = abs(grain - 0.5) * 0.1 * intensity;

        // Strong vignette — classic film noir look
        float2 v = uv * (1.0 - uv);
        float vig = v.x * v.y * 15.0;
        float vigAmount = 1.0 - pow(vig, 0.3);
        float vigDark = vigAmount * 0.25 * intensity;

        // Occasional film scratch (thin vertical line)
        float scratchX = fract(sin(floor(time * 2.0) * 73.156) * 43758.5);
        float scratchDark = smoothstep(0.001, 0.0, abs(uv.x - scratchX)) * 0.15 * intensity;

        // Premultiplied: neutral wash adds gray color, effects add darkening
        float darkAlpha = clamp(grainDark + vigDark + scratchDark, 0.0, 0.35);
        float totalAlpha = clamp(washAlpha + darkAlpha, 0.0, 0.75);
        float3 color = neutral * washAlpha;

        return float4(color, totalAlpha);
    }
    """

    // MARK: - Amber Monitor Lite — CRT overlay, macOS Color Tint handles amber color

    private static let amberLiteShader = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 outSize = uniforms.outputSize.xy;
        float intensity = uniforms.intensity;
        float time = float(uniforms.frameCount) / 60.0;

        // Scanlines — macOS Color Tint handles amber color, we add strong CRT structure
        float scanY = uv.y * outSize.y;
        float scanline = sin(scanY * 3.14159) * 0.5 + 0.5;
        float scanDark = pow(scanline, 1.2) * 0.4 * intensity;

        // Phosphor mask — aperture grille style, prominent
        float maskX = fract(uv.x * outSize.x / 3.0);
        float mask = smoothstep(0.0, 0.2, maskX) * smoothstep(1.0, 0.8, maskX);
        float maskDark = (1.0 - mask) * 0.14 * intensity;

        // Vignette — CRT tube edge darkening
        float2 v = uv * (1.0 - uv);
        float vig = v.x * v.y * 15.0;
        float vigAmount = 1.0 - pow(vig, 0.4);
        float vigDark = vigAmount * 0.22 * intensity;

        // Phosphor flicker
        float flicker = sin(time * 50.0) * 0.008 * intensity;

        // Corner shadow
        float2 centered = uv * 2.0 - 1.0;
        float cornerDist = dot(centered, centered);
        float cornerDark = smoothstep(0.8, 1.6, cornerDist) * 0.3 * intensity;

        float alpha = clamp(scanDark + maskDark + vigDark + flicker + cornerDark, 0.0, 0.65);
        return float4(0.0, 0.0, 0.0, alpha);
    }
    """

    // MARK: - VHS Lite — tracking lines + noise overlay

    private static let vhsLiteShader = """
    float rand_vhs(float2 co) {
        return fract(sin(dot(co, float2(12.9898, 78.233))) * 43758.5453);
    }

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 outSize = uniforms.outputSize.xy;
        float intensity = uniforms.intensity;
        float time = float(uniforms.frameCount) / 60.0;

        float alpha = 0.0;

        // VHS noise — coarse grain
        float noise = rand_vhs(float2(floor(uv.x * outSize.x / 2.0), floor(uv.y * outSize.y / 2.0)) + time * 7.0);
        alpha += (noise - 0.5) * 0.08 * intensity;

        // Horizontal tracking lines — moves vertically
        float trackY = fract(uv.y + time * 0.05);
        float trackBand = smoothstep(0.0, 0.02, trackY) * smoothstep(0.06, 0.04, trackY);
        alpha += trackBand * 0.25 * intensity;

        // Second tracking line at different speed
        float trackY2 = fract(uv.y - time * 0.12 + 0.5);
        float trackBand2 = smoothstep(0.0, 0.015, trackY2) * smoothstep(0.04, 0.025, trackY2);
        alpha += trackBand2 * 0.2 * intensity;

        // Head switching noise at bottom
        float bottomNoise = smoothstep(0.92, 0.98, uv.y) * rand_vhs(float2(uv.x * 50.0, time * 3.0)) * 0.3 * intensity;
        alpha += bottomNoise;

        // Slight color bleed tint (cyan-ish VHS look)
        float3 tint = float3(0.0, 0.02, 0.04) * intensity;

        // Scanlines (VHS has visible lines)
        float scanY = uv.y * outSize.y;
        float scanline = sin(scanY * 3.14159 * 0.5) * 0.5 + 0.5;
        alpha += pow(scanline, 1.5) * 0.15 * intensity;

        // Vignette — old TV tube edge darkening
        float2 v = uv * (1.0 - uv);
        float vig = v.x * v.y * 15.0;
        float vigAmount = 1.0 - pow(vig, 0.45);
        alpha += vigAmount * 0.18 * intensity;

        alpha = clamp(alpha, 0.0, 0.6);

        // Composite: blend overlay with source (webcam pass-through)
        float4 src = source.sample(s, uv);
        return float4(mix(src.rgb, tint, alpha), max(src.a, alpha));
    }
    """

    // MARK: - Scanlines Lite — visible coarse scanlines

    private static let scanlinesLiteShader = """
    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float2 outSize = uniforms.outputSize.xy;
        float intensity = uniforms.intensity;

        // Coarse scanlines — every 3rd pixel row is dark, clearly visible
        float lineScale = 3.0;
        float row = fract(uv.y * outSize.y / lineScale);

        // Dark band in the gap between scan rows
        float dark = (row < 0.35) ? 1.0 : 0.0;
        float alpha = dark * 0.4 * intensity;
        alpha = clamp(alpha, 0.0, 0.45);

        // Composite: blend overlay with source (webcam pass-through)
        float4 src = source.sample(s, uv);
        float3 overlayColor = float3(0.0, 0.0, 0.0);
        return float4(mix(src.rgb, overlayColor, alpha), max(src.a, alpha));
    }
    """

    // MARK: - Film Scratches Lite — vertical scratches + dust + flicker

    private static let grainLiteShader = """
    float rand_fs(float2 co) {
        return fract(sin(dot(co, float2(12.9898, 78.233))) * 43758.5453);
    }

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float intensity = uniforms.intensity;
        float time = float(uniforms.frameCount) / 60.0;

        float alpha = 0.0;

        // --- Film scratches — thin vertical lines that drift ---
        // Scratch 1: persistent, slow drift
        float scratchX1 = fract(sin(floor(time * 0.8) * 73.156) * 43758.5);
        float scratch1 = smoothstep(0.0015, 0.0, abs(uv.x - scratchX1));
        alpha += scratch1 * 0.25 * intensity;

        // Scratch 2: faster, thinner
        float scratchX2 = fract(sin(floor(time * 2.5) * 37.91) * 23421.6);
        float scratch2 = smoothstep(0.001, 0.0, abs(uv.x - scratchX2));
        alpha += scratch2 * 0.18 * intensity;

        // Scratch 3: intermittent, partial height
        float scratchX3 = fract(sin(floor(time * 1.2) * 91.47) * 67832.1);
        float scratch3 = smoothstep(0.001, 0.0, abs(uv.x - scratchX3));
        float partialH = smoothstep(0.1, 0.15, uv.y) * smoothstep(0.85, 0.8, uv.y);
        alpha += scratch3 * partialH * 0.2 * intensity;

        // --- Frame flicker — subtle brightness variation ---
        float flicker = sin(time * 12.0) * 0.015 * intensity;
        alpha += flicker;

        // --- Dust specks — sparse, random dark spots ---
        float speckSeed = floor(time * 3.0);
        float speck1 = smoothstep(0.006, 0.0, length(uv - float2(
            fract(sin(speckSeed * 12.34) * 43758.5),
            fract(sin(speckSeed * 56.78) * 23421.6)
        )));
        float speck2 = smoothstep(0.004, 0.0, length(uv - float2(
            fract(sin(speckSeed * 89.01) * 67832.1),
            fract(sin(speckSeed * 23.45) * 91827.3)
        )));
        alpha += (speck1 + speck2) * 0.3 * intensity;

        // --- Vignette — projector light falloff ---
        float2 v = uv * (1.0 - uv);
        float vig = v.x * v.y * 15.0;
        float vigAmount = 1.0 - pow(vig, 0.5);
        alpha += vigAmount * 0.1 * intensity;

        alpha = clamp(alpha, 0.0, 0.4);

        // Composite: blend overlay with source (webcam pass-through)
        float4 src = source.sample(s, uv);
        float3 overlayColor = float3(0.0, 0.0, 0.0);
        return float4(mix(src.rgb, overlayColor, alpha), max(src.a, alpha));
    }
    """

    // MARK: - Joel GDV x NTSC Hybrid v4 — Special Thx

    private static let joelGdvNtscShader = """
    float2 curveUV_gdv(float2 uv, float cx, float cy) {
        uv = uv * 2.0 - 1.0;
        uv *= float2(1.0 + (uv.y * uv.y) * cx, 1.0 + (uv.x * uv.x) * cy);
        return uv * 0.5 + 0.5;
    }

    // Bright horizontal refresh band drifting downward
    float refreshBand(float2 uv, float time) {
        float bandPos = fract(time * 0.15);
        float dist    = abs(fract(uv.y - bandPos) - 0.5);
        float band    = smoothstep(0.025, 0.0, dist);
        return 1.0 + band * 0.18;
    }

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float intensity   = clamp(uniforms.intensity, 0.0, 1.0);
        float time        = float(uniforms.frameCount) / 60.0;
        float2 texSize    = uniforms.sourceSize.xy;
        float2 outputSize = uniforms.outputSize.xy;

        // Reduced edge curvature (was 0.03/0.04): keeps the GDV look but halves the
        // see-vs-click cursor mismatch near the edges, where the overlay is warped but
        // the OS cursor is not. Clicks always land correctly regardless.
        float2 uv = curveUV_gdv(in.texCoord, 0.015 * intensity, 0.02 * intensity);

        if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0)
            return float4(0.0, 0.0, 0.0, sampleSourceAlpha(source, s, in.texCoord));

        float3 original = source.sample(s, uv).rgb;
        float3 color    = original;

        // Dot crawl
        float dotCrawl = sin(uv.x * texSize.x * M_PI_F * 2.0 / 3.0 + time * M_PI_F * 2.0) * 0.03 * intensity;
        color.r += dotCrawl;
        color.b -= dotCrawl;

        // Chroma fringing
        float chromaSpread = 0.0025 * intensity;
        float cr = source.sample(s, clamp(uv + float2(chromaSpread, 0.0), float2(0.0), float2(1.0))).r;
        float cb = source.sample(s, clamp(uv - float2(chromaSpread, 0.0), float2(0.0), float2(1.0))).b;
        color.r  = mix(color.r, cr, 0.5 * intensity);
        color.b  = mix(color.b, cb, 0.5 * intensity);

        // Luma bandwidth blur
        float3 tap1 = source.sample(s, clamp(uv + float2(1.0 / texSize.x, 0.0), float2(0.0), float2(1.0))).rgb;
        float3 tap2 = source.sample(s, clamp(uv - float2(1.0 / texSize.x, 0.0), float2(0.0), float2(1.0))).rgb;
        color = mix(color, (color * 0.6 + tap1 * 0.2 + tap2 * 0.2), 0.4 * intensity);

        // Rainbow edge artifacts
        float luma    = dot(original, float3(0.299, 0.587, 0.114));
        float lumaR   = dot(source.sample(s, clamp(uv + float2(1.5 / texSize.x, 0.0), float2(0.0), float2(1.0))).rgb, float3(0.299, 0.587, 0.114));
        float edgeStr = abs(luma - lumaR);
        float rainbow = sin(uv.x * texSize.x * M_PI_F + time * 3.0) * edgeStr * 0.15 * intensity;
        color.r += rainbow;
        color.g -= rainbow * 0.5;
        color.b += rainbow;

        // Vertical softness
        float3 vTap = source.sample(s, clamp(uv + float2(0.0, 0.5 / texSize.y), float2(0.0), float2(1.0))).rgb;
        color = mix(color, (color * 0.8 + vTap * 0.2), 0.2 * intensity);

        // NTSC warm tint
        color *= float3(1.03, 1.0, 0.97);

        // 525-line scanlines
        float scanline = 1.0 - 0.08 * intensity + 0.08 * intensity * sin(uv.y * 525.0 * M_PI_F);
        color *= scanline;

        // Aperture grille mask (branchless)
        float col   = uv.x * outputSize.x;
        float phase = fract(fmod(col, 3.0) / 3.0);
        float3 mask;
        mask.r = 0.2 + 0.8 * (smoothstep(0.0,  0.15, phase) * smoothstep(0.48, 0.33, phase));
        mask.g = 0.2 + 0.8 * (smoothstep(0.33, 0.48, phase) * smoothstep(0.81, 0.66, phase));
        mask.b = 0.2 + 0.8 * (smoothstep(0.66, 0.81, phase) * smoothstep(1.0,  0.85, phase));
        color *= mix(float3(1.0), mask, 0.3 * intensity);

        // GDV 5-tap horizontal glow
        float3 glow = float3(0.0);
        glow += source.sample(s, clamp(uv + float2(-3.0 / texSize.x, 0.0), float2(0.0), float2(1.0))).rgb;
        glow += source.sample(s, clamp(uv + float2(-1.5 / texSize.x, 0.0), float2(0.0), float2(1.0))).rgb;
        glow += source.sample(s, uv).rgb;
        glow += source.sample(s, clamp(uv + float2( 1.5 / texSize.x, 0.0), float2(0.0), float2(1.0))).rgb;
        glow += source.sample(s, clamp(uv + float2( 3.0 / texSize.x, 0.0), float2(0.0), float2(1.0))).rgb;
        glow /= 5.0;
        color += glow * 0.15 * intensity;

        // Bright refresh band
        color *= refreshBand(uv, time);
        color  = clamp(color, 0.0, 1.5);

        color = mix(original, clamp(color, 0.0, 1.0), intensity);

        // Vignette
        color = applyVignette(color, in.texCoord, uniforms.vignetteIntensity);

        return float4(clamp(color, 0.0, 1.0), sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    // MARK: - Retro Crisis (GDV-NTSC) — single-pass Metal approximations of the multi-pass
    // crt-guest-advanced-ntsc "Retro Crisis" preset pack (Guest.r). Two looks the pack centres
    // on: a "Dirty" composite signal (full NTSC artifacts) and a "Clean" RGB feed (no composite
    // noise, crisp mask + scanlines). Not a 1:1 port of the 18-pass chain — a tuned likeness.

    private static let retroCrisisCompositeShader = """
    float2 rcCurve(float2 uv, float cx, float cy) {
        uv = uv * 2.0 - 1.0;
        uv *= float2(1.0 + (uv.y * uv.y) * cx, 1.0 + (uv.x * uv.x) * cy);
        return uv * 0.5 + 0.5;
    }

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float intensity   = clamp(uniforms.intensity, 0.0, 1.0);
        float time        = float(uniforms.frameCount) / 60.0;
        float2 texSize    = uniforms.sourceSize.xy;
        float2 outputSize = uniforms.outputSize.xy;

        float2 uv = rcCurve(in.texCoord, 0.020 * intensity, 0.028 * intensity);
        if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0)
            return float4(0.0, 0.0, 0.0, sampleSourceAlpha(source, s, in.texCoord));

        float3 original = source.sample(s, uv).rgb;
        float3 color    = original;

        // Composite dot crawl
        float dotCrawl = sin(uv.x * texSize.x * M_PI_F * 2.0 / 3.0 + time * M_PI_F * 2.0) * 0.05 * intensity;
        color.r += dotCrawl;
        color.b -= dotCrawl;

        // Chroma fringing
        float cs = 0.0040 * intensity;
        float cr = source.sample(s, clamp(uv + float2(cs, 0.0), float2(0.0), float2(1.0))).r;
        float cb = source.sample(s, clamp(uv - float2(cs, 0.0), float2(0.0), float2(1.0))).b;
        color.r  = mix(color.r, cr, 0.65 * intensity);
        color.b  = mix(color.b, cb, 0.65 * intensity);

        // Luma bandwidth blur (composite softness)
        float3 t1 = source.sample(s, clamp(uv + float2(1.0 / texSize.x, 0.0), float2(0.0), float2(1.0))).rgb;
        float3 t2 = source.sample(s, clamp(uv - float2(1.0 / texSize.x, 0.0), float2(0.0), float2(1.0))).rgb;
        color = mix(color, color * 0.5 + t1 * 0.25 + t2 * 0.25, 0.5 * intensity);

        // Rainbow edge artifacts
        float luma    = dot(original, float3(0.299, 0.587, 0.114));
        float lumaR   = dot(source.sample(s, clamp(uv + float2(1.5 / texSize.x, 0.0), float2(0.0), float2(1.0))).rgb, float3(0.299, 0.587, 0.114));
        float edge    = abs(luma - lumaR);
        float rainbow = sin(uv.x * texSize.x * M_PI_F + time * 3.0) * edge * 0.22 * intensity;
        color.r += rainbow;
        color.g -= rainbow * 0.5;
        color.b += rainbow;

        // NTSC warm tint
        color *= float3(1.03, 1.0, 0.97);

        // 525-line scanlines
        float scan  = 0.5 + 0.5 * sin(uv.y * 525.0 * M_PI_F);
        float depth = 0.10 * intensity;
        color *= 1.0 - depth + depth * scan;

        // Slot / aperture-grille mask
        float colpx = uv.x * outputSize.x;
        float phase = fract(fmod(colpx, 3.0) / 3.0);
        float3 mask;
        mask.r = 0.22 + 0.78 * (smoothstep(0.0,  0.15, phase) * smoothstep(0.48, 0.33, phase));
        mask.g = 0.22 + 0.78 * (smoothstep(0.33, 0.48, phase) * smoothstep(0.81, 0.66, phase));
        mask.b = 0.22 + 0.78 * (smoothstep(0.66, 0.81, phase) * smoothstep(1.0,  0.85, phase));
        color *= mix(float3(1.0), mask, 0.32 * intensity);

        // Horizontal glow / bloom
        float3 glow = float3(0.0);
        glow += source.sample(s, clamp(uv + float2(-3.0 / texSize.x, 0.0), float2(0.0), float2(1.0))).rgb;
        glow += source.sample(s, clamp(uv + float2(-1.5 / texSize.x, 0.0), float2(0.0), float2(1.0))).rgb;
        glow += source.sample(s, uv).rgb;
        glow += source.sample(s, clamp(uv + float2( 1.5 / texSize.x, 0.0), float2(0.0), float2(1.0))).rgb;
        glow += source.sample(s, clamp(uv + float2( 3.0 / texSize.x, 0.0), float2(0.0), float2(1.0))).rgb;
        glow /= 5.0;
        color += glow * 0.18 * intensity;

        color = mix(original, clamp(color, 0.0, 1.0), intensity);
        color = applyVignette(color, in.texCoord, uniforms.vignetteIntensity);
        return float4(clamp(color, 0.0, 1.0), sampleSourceAlpha(source, s, in.texCoord));
    }
    """

    private static let retroCrisisRGBShader = """
    float2 rcCurve(float2 uv, float cx, float cy) {
        uv = uv * 2.0 - 1.0;
        uv *= float2(1.0 + (uv.y * uv.y) * cx, 1.0 + (uv.x * uv.x) * cy);
        return uv * 0.5 + 0.5;
    }

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        texture2d<float> source [[texture(0)]],
        sampler s [[sampler(0)]]
    ) {
        float intensity   = clamp(uniforms.intensity, 0.0, 1.0);
        float2 texSize    = uniforms.sourceSize.xy;
        float2 outputSize = uniforms.outputSize.xy;

        float2 uv = rcCurve(in.texCoord, 0.015 * intensity, 0.020 * intensity);
        if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0)
            return float4(0.0, 0.0, 0.0, sampleSourceAlpha(source, s, in.texCoord));

        float3 original = source.sample(s, uv).rgb;
        float3 color    = original;

        // Clean RGB: light sharpen instead of composite blur
        float3 blur = (source.sample(s, clamp(uv + float2(1.0 / texSize.x, 0.0), float2(0.0), float2(1.0))).rgb
                     + source.sample(s, clamp(uv - float2(1.0 / texSize.x, 0.0), float2(0.0), float2(1.0))).rgb) * 0.5;
        color = clamp(color + (color - blur) * 0.35 * intensity, 0.0, 1.5);

        // Brightness-weighted scanlines (guest-style: bright lines bleed less)
        float lum   = dot(color, float3(0.299, 0.587, 0.114));
        float scan  = 0.5 + 0.5 * sin(uv.y * outputSize.y * M_PI_F);
        float depth = mix(0.12, 0.03, lum) * intensity;
        color *= 1.0 - depth + depth * scan;

        // Aperture-grille / slot mask
        float colpx = uv.x * outputSize.x;
        float phase = fract(fmod(colpx, 3.0) / 3.0);
        float3 mask;
        mask.r = 0.25 + 0.75 * (smoothstep(0.0,  0.15, phase) * smoothstep(0.48, 0.33, phase));
        mask.g = 0.25 + 0.75 * (smoothstep(0.33, 0.48, phase) * smoothstep(0.81, 0.66, phase));
        mask.b = 0.25 + 0.75 * (smoothstep(0.66, 0.81, phase) * smoothstep(1.0,  0.85, phase));
        color *= mix(float3(1.0), mask, 0.28 * intensity);

        // Subtle horizontal phosphor glow
        float3 glow = source.sample(s, clamp(uv + float2(-2.0 / texSize.x, 0.0), float2(0.0), float2(1.0))).rgb
                    + source.sample(s, clamp(uv + float2( 2.0 / texSize.x, 0.0), float2(0.0), float2(1.0))).rgb;
        color += glow * 0.06 * intensity;

        color = mix(original, clamp(color, 0.0, 1.0), intensity);
        color = applyVignette(color, in.texCoord, uniforms.vignetteIntensity);
        return float4(clamp(color, 0.0, 1.0), sampleSourceAlpha(source, s, in.texCoord));
    }
    """

}
