import Foundation

/// The `crt-beam-sim` preset: Blur Busters' CRT Beam Simulator, ported to Metal from the HLSL
/// that ships in ShaderBeam (github.com/mausimus/ShaderBeam, `Shaders/CRTBeamSimulator.hlsl`).
///
/// It is not a look but a rolling scan in time: every panel refresh draws the band the simulated
/// electron beam is passing, from the last three tube refreshes' pictures. So it needs what no
/// other preset gets — the frame ring and beam position that `RetroRenderer` binds at texture
/// 1-2 and buffer 1 (see `BeamSimulator.swift`) — and at least two panel refreshes per tube Hz.
/// With fewer it shows the picture unchanged instead of flashing at a rate no CRT ever had.
///
/// Original algorithm and shader:
///
///     Blur Busters CRT Beam Simulator BFI, With Seamless Gamma Correction
///     https://www.shadertoy.com/view/XfKfWd  -  https://blurbusters.com/crt
///     CREDIT: Teamwork of Mark Rejhon @BlurBusters & Timothy Lottes @NOTimothyLottes
///
///     MIT License
///
///     Copyright 2024 Mark Rejhon (@BlurBusters) & Timothy Lottes (@NOTimothyLottes)
///
///     Permission is hereby granted, free of charge, to any person obtaining a copy
///     of this software and associated documentation files (the "Software"), to deal
///     in the Software without restriction, including without limitation the rights
///     to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
///     copies of the Software, and to permit persons to whom the Software is
///     furnished to do so, subject to the following conditions:
///
///     The above copyright notice and this permission notice shall be included in
///     all copies or substantial portions of the Software.
///
///     THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
///     IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
///     FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
///     AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
///     LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
///     OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
///     THE SOFTWARE.
///
/// Adapted for ShaderBeam by mausimus:
///
///     ShaderBeam: shader effect overlay
///     MIT License
///
///     Copyright (c) 2025-2026 mausimus
///
///     Permission is hereby granted, free of charge, to any person obtaining a copy
///     of this software and associated documentation files (the "Software"), to deal
///     in the Software without restriction, including without limitation the rights
///     to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
///     copies of the Software, and to permit persons to whom the Software is
///     furnished to do so, subject to the following conditions:
///
///     The above copyright notice and this permission notice shall be included in all
///     copies or substantial portions of the Software.
///
///     THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
///     IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
///     FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
///     AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
///     LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
///     OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
///     SOFTWARE.
///
/// What changed in the port: HLSL to Metal syntax; the cbuffer became `BeamParams` at buffer 1;
/// the scan direction is fixed to ShaderBeam's default, top to bottom, so `tubePos` is the
/// texture row; the result is mixed with the current picture by the preset's intensity like
/// every other preset; and the fewer-than-two-refreshes fallback above. The algorithm itself,
/// gamma 2.2 and gain 0.5 (ShaderBeam's defaults) are unchanged.
enum BeamSimShader {
    static let source = """
    // Mirrors `BeamParams` in BeamSimulator.swift.
    struct BeamParams {
        float gamma;
        float gainVsBlur;
        float effectiveFramesPerHz;   // panel refreshes per simulated CRT refresh
        float crtRasterPos;           // 0..1, where the beam is in this CRT refresh
        float crtHzCounter;           // CRT refresh number (only differences are used)
    };

    float beamSelF1(float a, float b, bool p) { return p ? b : a; }

    // sRGB encode/decode with the display gamma (HARDWARE_SRGB == 0: the drawable is bgra8Unorm).
    // HLSL's clamp(x, lo, hi) is min(max(x, lo), hi), kept as such: lo can exceed hi here.
    float beamLinear2srgb(float c, float gamma) {
        float3 j = float3(0.0031308 * 12.92, 12.92, 1.0 / gamma);
        float2 k = float2(1.055, -0.055);
        return min(max(j.x, c * j.y), pow(c, j.z) * k.x + k.y);
    }
    float3 beamLinear2srgb(float3 c, float gamma) {
        return float3(beamLinear2srgb(c.r, gamma), beamLinear2srgb(c.g, gamma), beamLinear2srgb(c.b, gamma));
    }
    float beamSrgb2linear(float c, float gamma) {
        float3 j = float3(0.04045, 1.0 / 12.92, gamma);
        float2 k = float2(1.0 / 1.055, 0.055 / 1.055);
        return beamSelF1(c * j.y, pow(c * k.x + k.y, j.z), c > j.x);
    }
    float3 beamSrgb2linear(float3 c, float gamma) {
        return float3(beamSrgb2linear(c.r, gamma), beamSrgb2linear(c.g, gamma), beamSrgb2linear(c.b, gamma));
    }

    // The three trailing CRT refreshes: iChannel0 = current, 1 = previous, 2 = the one before.
    float3 beamPixelFromOrigFrame(float2 uv, float getFromHzNumber, float currentHzCounter,
                                  texture2d<float> c0, texture2d<float> c1, texture2d<float> c2, sampler s) {
        float age = currentHzCounter - getFromHzNumber;
        if (age < 1) return c0.sample(s, uv, level(0.0)).rgb;
        if (age < 2) return c1.sample(s, uv, level(0.0)).rgb;
        if (age < 3) return c2.sample(s, uv, level(0.0)).rgb;
        return float3(0.0);
    }

    // CRT rolling scan with phosphor fade + brightness redistributor (variable per-pixel MPRT):
    // each pixel emits its photon budget as early as possible after the beam passes, spilling
    // into the next refresh when one refresh cannot hold it.
    float3 beamPixelFromSimulatedCRT(float2 uv, float crtRasterPos, float crtHzCounter, float framesPerHz,
                                     float tubePos, float gamma, float gainVsBlur,
                                     texture2d<float> c0, texture2d<float> c1, texture2d<float> c2, sampler s) {
        float3 pixelPrev2 = beamSrgb2linear(beamPixelFromOrigFrame(uv, crtHzCounter - 2.0, crtHzCounter, c0, c1, c2, s), gamma);
        float3 pixelPrev1 = beamSrgb2linear(beamPixelFromOrigFrame(uv, crtHzCounter - 1.0, crtHzCounter, c0, c1, c2, s), gamma);
        float3 pixelCurr  = beamSrgb2linear(beamPixelFromOrigFrame(uv, crtHzCounter,       crtHzCounter, c0, c1, c2, s), gamma);

        float3 result = float3(0.0);

        float brightnessScale = framesPerHz * gainVsBlur;
        float3 colorPrev2 = pixelPrev2 * brightnessScale;
        float3 colorPrev1 = pixelPrev1 * brightnessScale;
        float3 colorCurr  = pixelCurr  * brightnessScale;

        for (int ch = 0; ch < 3; ch++) {
            float Lprev2 = colorPrev2[ch];
            float Lprev1 = colorPrev1[ch];
            float Lcurr  = colorCurr[ch];

            if (Lprev2 <= 0.0 && Lprev1 <= 0.0 && Lcurr <= 0.0) {
                result[ch] = 0.0;
                continue;
            }

            float tubeFrame = tubePos * framesPerHz;
            float fStart = crtRasterPos * framesPerHz;
            float fEnd = fStart + 1.0;

            float startPrev2 = tubeFrame - framesPerHz;
            float endPrev2 = startPrev2 + Lprev2;
            float startPrev1 = tubeFrame;
            float endPrev1 = startPrev1 + Lprev1;
            float startCurr = tubeFrame + framesPerHz;   // fixes the seam at the top edge
            float endCurr = startCurr + Lcurr;

            float overlapPrev2 = max(0.0, min(endPrev2, fEnd) - max(startPrev2, fStart));
            float overlapPrev1 = max(0.0, min(endPrev1, fEnd) - max(startPrev1, fStart));
            float overlapCurr  = max(0.0, min(endCurr,  fEnd) - max(startCurr,  fStart));

            result[ch] = overlapPrev2 + overlapPrev1 + overlapCurr;
        }

        return beamLinear2srgb(result, gamma);
    }

    fragment float4 fragment_main(
        VertexOut in [[stage_in]],
        constant Uniforms& uniforms [[buffer(0)]],
        constant BeamParams& beam [[buffer(1)]],
        texture2d<float> source [[texture(0)]],
        texture2d<float> prev1 [[texture(1)]],
        texture2d<float> prev2 [[texture(2)]],
        sampler s [[sampler(0)]]
    ) {
        float2 uv = in.texCoord;
        float4 original = source.sample(s, uv);
        float3 color = original.rgb;

        // Fewer than two panel refreshes per CRT refresh leave nothing to scan with.
        if (beam.effectiveFramesPerHz >= 2.0) {
            float tubePos = uv.y;   // scan direction: top to bottom (ShaderBeam's default)
            float3 crt = beamPixelFromSimulatedCRT(uv, beam.crtRasterPos, beam.crtHzCounter,
                                                   beam.effectiveFramesPerHz, tubePos,
                                                   beam.gamma, beam.gainVsBlur,
                                                   source, prev1, prev2, s);
            color = mix(original.rgb, crt, uniforms.intensity);
        }
        color = applyVignette(color, uv, uniforms.vignetteIntensity);
        return float4(color, original.a);
    }
    """
}
