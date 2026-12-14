// =====================================================================================
//  composite6: auto exposure. One fragment (EXPOSURE_TEXEL) averages log2 luminance over a
//  16x9 grid of a low mip of colortex0 (centre-weighted), then smooths it over time.
//  colortex9 is 512x513 and also holds the colored-light volume: every other texel is copied
//  through unchanged (writing all of it keeps Iris' ping-pong buffers consistent).
// =====================================================================================
#include "/lib/header.glsl"

const bool colortex0MipmapEnabled = true;

#ifdef VSH
void main() { gl_Position = ftransform(); }
#else
/* RENDERTARGETS: 9 */
layout(location = 0) out vec4 outExposure;

void main() {
    ivec2 px = ivec2(gl_FragCoord.xy);
    if (px != EXPOSURE_TEXEL) { outExposure = texelFetch(colortex9, px, 0); return; }
    float prev = texelFetch(colortex9, EXPOSURE_TEXEL, 0).r;
#ifdef AUTO_EXPOSURE
    float sumLog = 0.0, wsum = 0.0;
    for (int y = 0; y < 9; y++)
    for (int x = 0; x < 16; x++) {
        vec2 p = (vec2(x, y) + 0.5) / vec2(16.0, 9.0);
        float l = luminance(textureLod(colortex0, p, 5.0).rgb);
        float w = exp(-dot(p - 0.5, p - 0.5) * 4.0);   // centre-weighted metering
        sumLog += log2(max(l, 1e-5)) * w; wsum += w;
    }
    float avgLum = exp2(sumLog / wsum);
    // Target: middle grey 0.18, but let night stay darker (perceptual "Purkinje-ish" bias).
    float key = 0.18 * mix(0.25, 1.0, smoothstep(0.0005, 0.05, avgLum));
    float target = clamp(key / avgLum, 0.03, 25.0) * exp2(EXPOSURE_BIAS);
    if (prev <= 0.0 || isnan(prev)) prev = target;
    float rate = 1.0 - exp(-frameTime * EXPOSURE_SPEED * (target > prev ? 0.7 : 1.4));
    // Interpolate in log space: perceptually uniform adaptation.
    float e = exp2(mix(log2(prev), log2(target), rate));
    outExposure = vec4(e, avgLum, 0.0, 1.0);
#else
    outExposure = vec4(MANUAL_EXPOSURE, 0.0, 0.0, 1.0);
#endif
}
#endif
