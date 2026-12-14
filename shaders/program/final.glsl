// =====================================================================================
//  final: sharpen → chromatic aberration → bloom → exposure → tonemap (AgX / ACES / Lottes)
//         → cold cinematic grade → vignette → film grain → letterbox → dither.
// =====================================================================================
#include "/lib/header.glsl"

const bool colortex0MipmapEnabled = true;

#ifdef VSH
out vec2 uv;
flat out float exposure;   // fetched once per vertex, not per pixel
flat out vec2 sunUV;       // screen position of the sun (or moon at night)
flat out vec3 glareColor;  // light colour x visibility; 0 when the sun is hidden

// How much of the sun is visible: 13 taps over the disc against terrain depth and the
// quarter-res cloud transmittance. Runs per vertex (4x per frame), never per pixel.
float sunVisibility(vec2 c) {
    float r = 0.012;
    float vis = 0.0;
    for (int i = 0; i < 13; i++) {
        vec2 p = c + (i == 0 ? vec2(0.0) : vogelDisk(i - 1, 12, 0.0) * r * vec2(1.0 / aspectRatio, 1.0));
        if (any(lessThan(p, vec2(0.0))) || any(greaterThan(p, vec2(1.0)))) continue;
        float sky = step(1.0, textureLod(depthtex0, p, 0.0).r);
#ifdef DISTANT_HORIZONS
        sky *= step(1.0, textureLod(dhDepthTex0, p, 0.0).r);
#endif
#ifdef VOLUMETRIC_CLOUDS
        float T = textureLod(colortex8, p * 0.5, 0.0).a;   // clouds live in the lower-left quadrant
        sky *= T * smoothstep(0.08, 0.7, T);
#endif
        vis += sky;
    }
    return vis / 13.0;
}

void main() {
    gl_Position = ftransform();
    uv = gl_MultiTexCoord0.xy;
    exposure = texelFetch(colortex9, EXPOSURE_TEXEL, 0).r;
    if (isnan(exposure) || exposure <= 0.0) exposure = 1.0;

    vec4 clip = gbufferProjection * vec4(normalize(shadowLightPosition) * 100.0, 1.0);
    sunUV = clip.xy / max(clip.w, 1e-4) * 0.5 + 0.5;
    glareColor = vec3(0.0);
#ifdef DIM_END
    if (false) {
#else
    if (clip.w > 0.0 && isEyeInWater == 0) {
#endif
        vec3 lightE = sunAngle < 0.5 ? fetchSunColor() : fetchMoonColor();
        // Fade out smoothly as the sun leaves the frame instead of popping.
        vec2 edge = smoothstep(vec2(-0.15), vec2(0.05), sunUV) * smoothstep(vec2(1.15), vec2(0.95), sunUV);
        glareColor = lightE * sunVisibility(clamp(sunUV, 0.0, 1.0)) * edge.x * edge.y * (1.0 - blindness);
    }
}
#else
in vec2 uv;
flat in float exposure;
flat in vec2 sunUV;
flat in vec3 glareColor;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

// ---------------------------------------------------------------- AgX (Sobotka), polynomial fit
vec3 agxContrast(vec3 x) {
    vec3 x2 = x * x, x4 = x2 * x2;
    return 15.5 * x4 * x2 - 40.14 * x4 * x + 31.96 * x4 - 6.868 * x2 * x + 0.4298 * x2 + 0.1191 * x - 0.00232;
}
vec3 agx(vec3 c) {
    const mat3 inset = mat3(0.842479062253094, 0.0423282422610123, 0.0423756549057051,
                            0.0784335999999992, 0.878468636469772, 0.0784336,
                            0.0792237451477643, 0.0791661274605434, 0.879142973793104);
    const mat3 outset = mat3(1.19687900512017, -0.0528968517574562, -0.0529716355144438,
                             -0.0980208811401368, 1.15190312990417, -0.0980434501171241,
                             -0.0990297440797205, -0.0989611768448433, 1.15107367264116);
    const float minEv = -12.47393, maxEv = 4.026069;
    c = inset * c;
    c = clamp(log2(max(c, 1e-10)), minEv, maxEv);
    c = (c - minEv) / (maxEv - minEv);
    c = agxContrast(c);
    // "Look": slight extra punch while staying desaturated (cold cinematic).
    vec3 slope = vec3(1.0), power = vec3(1.08);
    c = pow(max(c * slope, 0.0), power);
    float lum = dot(c, vec3(0.2126, 0.7152, 0.0722));
    c = lum + (c - lum) * 1.12;              // AgX base look is quite grey: restore some colour
    c = outset * c;
    return saturate(c);                      // display-encoded (≈ sRGB)
}

// ---------------------------------------------------------------- ACES fitted (S. Hill)
vec3 acesFitted(vec3 c) {
    const mat3 inM = mat3(0.59719, 0.07600, 0.02840, 0.35458, 0.90834, 0.13383, 0.04823, 0.01566, 0.83777);
    const mat3 outM = mat3(1.60475, -0.10208, -0.00327, -0.53108, 1.10813, -0.07276, -0.07367, -0.00605, 1.07602);
    c = inM * c;
    vec3 a = c * (c + 0.0245786) - 0.000090537;
    vec3 b = c * (0.983729 * c + 0.4329510) + 0.238081;
    return linearToSrgb(saturate(outM * (a / b)));
}

vec3 lottes(vec3 c) {
    const float a = 1.6, d = 0.977, hdrMax = 16.0, midIn = 0.18, midOut = 0.267;
    float b = (-pow(midIn, a) + pow(hdrMax, a) * midOut) / ((pow(hdrMax, a * d) - pow(midIn, a * d)) * midOut);
    float cc = (pow(hdrMax, a * d) * pow(midIn, a) - pow(hdrMax, a) * pow(midIn, a * d) * midOut) / ((pow(hdrMax, a * d) - pow(midIn, a * d)) * midOut);
    return linearToSrgb(pow(c, vec3(a)) / (pow(c, vec3(a * d)) * b + cc));
}

// ---------------------------------------------------------------- Grade (display space)
vec3 grade(vec3 c) {
    float l = luminance(c);
    c = mix(vec3(l), c, GRADE_SATURATION);
    // S-curve contrast around mid grey, keeping black and white fixed.
    vec3 s = c * c * (3.0 - 2.0 * c);
    c = mix(c, s, GRADE_CONTRAST - 1.0);
    // Split toning: teal shadows, neutral-warm highlights.
    float shadowW = (1.0 - smoothstep(0.0, 0.45, l)) * GRADE_SHADOW_TINT;
    float highW = smoothstep(0.55, 1.0, l) * GRADE_SHADOW_TINT * 0.5;
    c *= mix(vec3(1.0), vec3(0.90, 1.00, 1.07), shadowW);
    c *= mix(vec3(1.0), vec3(1.03, 1.00, 0.96), highW);
    return saturate(c);
}

vec3 bloom(vec2 p) {
    vec3 b = vec3(0.0);
    float wsum = 0.0;
    for (int lod = 2; lod <= 7; lod++) {
        float w = exp2(-float(lod - 2) * 0.35);
        vec2 ts = exp2(float(lod)) / viewSize();
        // 9-tap tent (1-2-1) on each mip level: hides the square footprint of box-filtered mips,
        // so bright sources (the sun!) bloom into round, smooth glows instead of blocks.
        vec3 c = vec3(0.0);
        for (int y = -1; y <= 1; y++)
        for (int x = -1; x <= 1; x++) {
            float k = (x == 0 ? 2.0 : 1.0) * (y == 0 ? 2.0 : 1.0);
            // Clamp what enters the bloom: a tiny, extremely bright source (the sun) would
            // otherwise fill whole mip texels and bloom into visible squares.
            vec3 s = textureLod(colortex0, p + ts * vec2(x, y), float(lod)).rgb;
            c += s * min(1.0, 6.0 / (exposure * max(luminance(s), 1e-6))) * k;
        }
        b += c / 16.0 * w; wsum += w;
    }
    return b / wsum;
}

void main() {
    ivec2 px = ivec2(gl_FragCoord.xy);
#if CINEMATIC_BARS == 1
    float barH = (1.0 - (viewWidth / 2.39) / viewHeight) * 0.5;
    if (uv.y < barH || uv.y > 1.0 - barH) { outColor = vec4(0.0, 0.0, 0.0, 1.0); return; }
#endif

    vec3 color = texelFetch(colortex0, px, 0).rgb;

    // Contrast-adaptive-ish sharpening to counter TAA softness.
    vec3 nb = texelFetch(colortex0, px + ivec2(1, 0), 0).rgb + texelFetch(colortex0, px - ivec2(1, 0), 0).rgb
            + texelFetch(colortex0, px + ivec2(0, 1), 0).rgb + texelFetch(colortex0, px - ivec2(0, 1), 0).rgb;
    float lc = luminance(color);
    float amt = TAA_SHARPNESS * 0.25 / (1.0 + abs(lc - luminance(nb) * 0.25) * 4.0);
    color = max(color + (color * 4.0 - nb) * amt, 0.0);

#ifdef CHROMATIC_ABERRATION
    vec2 dir = (uv - 0.5) * CA_STRENGTH * 0.004;
    color.r = textureLod(colortex0, uv + dir, 0.0).r;
    color.b = textureLod(colortex0, uv - dir, 0.0).b;
#endif

#ifdef BLOOM_ENABLED
    color = mix(color, bloom(uv), BLOOM_STRENGTH);
#endif

    // Veiling glare: light scattered inside a real lens. Point-spread function = a tight core
    // plus a wide inverse-square tail. Applied in scene-linear before exposure, so it
    // adapts with the image exactly like a real camera would.
    if (SUN_GLARE > 0.0 && maxOf(glareColor) > 0.0) {
        vec2 dv = (uv - sunUV) * vec2(aspectRatio, 1.0);
        float d = length(dv);
        // Lens point-spread function, calibrated against the sky next to the sun (~0.4-0.8):
        //  * steep power-law core: the overexposed white region ~2.5x the disc, with a fairly
        //    defined edge, the way a camera sensor clips the sun
        //  * medium halo fading into the sky over ~10% of the frame
        //  * faint wide veil (lens flare light spread over the whole image)
        float psf = 14.0 / pow(1.0 + sqr(d / 0.004), 1.5)
                  + 0.02 / (1.0 + sqr(d * 10.0))
                  + 0.006 / (1.0 + sqr(d * 3.0));
        color += glareColor * psf * SUN_GLARE;

        // Diffraction starburst from a 6-blade aperture: 3 lines through the source = 6 spikes.
        // Thin Gaussian across each line, ~1/r falloff along it, slight colour fringing
        // because longer wavelengths diffract further.
        if (SUN_STARBURST > 0.0) {
            vec3 star = vec3(0.0);
            for (int k = 0; k < 3; k++) {
                float a = 0.35 + float(k) * 1.04719755;          // 60° apart, rotated like a real iris
                vec2 dir = vec2(cos(a), sin(a));
                float along = abs(dot(dv, dir));
                float across = abs(dot(dv, vec2(-dir.y, dir.x)));
                float w = 0.0012 + along * 0.004;
                float fall = 0.002 / (0.002 + along) * smoothstep(0.22, 0.0, along);
                star += vec3(exp(-sqr(across / (w * 1.15))), exp(-sqr(across / w)), exp(-sqr(across / (w * 0.85)))) * fall;
            }
            color += glareColor * star * 1.2 * SUN_STARBURST;
        }
    }

    // Night vision (Purkinje shift). In the dark the eye switches to rods: colour fades,
    // and what is left shifts towards blue-green. This is what makes real night (and every
    // "day for night" film shot) look like night instead of a dim day. Bright things
    // (torches, lava, the moon) stay in colour because cones still see them.
    if (NIGHT_VISION_SHIFT > 0.0) {
        float scot = dot(color, vec3(0.05, 0.50, 0.45));
        float dark = smoothstep(3.0, 16.0, exposure);
        float keep = smoothstep(0.08, 0.7, luminance(color) * exposure);
        color = mix(color, scot * vec3(0.60, 0.82, 1.18), dark * (1.0 - keep) * NIGHT_VISION_SHIFT);
    }
    color *= exposure;
    // Cool white balance in scene-linear (before the tonemapper, like a camera WB).
    vec3 wb = mix(vec3(1.0), vec3(0.93, 0.98, 1.08), -(GRADE_TEMPERATURE));
    wb = GRADE_TEMPERATURE > 0.0 ? mix(vec3(1.0), vec3(1.07, 1.0, 0.92), GRADE_TEMPERATURE) : wb;
    color *= wb / luminance(wb);

#if TONEMAP == 0
    color = agx(color);
#elif TONEMAP == 1
    color = acesFitted(color);
#else
    color = lottes(color);
#endif
#if DEBUG_VIEW == 0
    color = grade(color);
#endif

    // Vignette (cos^4-ish natural falloff)
    vec2 vc = uv - 0.5; vc.x *= aspectRatio;
    color *= mix(1.0, pow(saturate(1.0 - dot(vc, vc) * 0.9), 2.0), VIGNETTE);

    // Film grain: luminance-dependent, strongest in mid-tones like real stock.
    float g = hash12(gl_FragCoord.xy + float(frameCounter % 1024) * 13.7) - 0.5;
    float lum = luminance(color);
    color += g * FILM_GRAIN * 0.12 * (lum * (1.0 - lum) * 4.0 + 0.1);

    // Triangular dither to 8 bit to kill banding in the sky.
    color += (hash12(gl_FragCoord.xy + 0.37) - hash12(gl_FragCoord.yx + 0.71)) / 255.0;
    outColor = vec4(saturate(color), 1.0);
}
#endif
