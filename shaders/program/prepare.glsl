// =====================================================================================
//  prepare: builds the 256x256 sky-view LUT (colortex4) once per frame.
//    rows 0..126   : sky radiance per (azimuth, elevation) — see skyLutUV()
//    row  127      : x=0 sun illuminance at the ground, x=1 moon, x=2 sky ambient radiance
//    rows 128..254 : the sun's Mie scattering without its phase function (same mapping)
//  Every other pass (including vertex shaders) reads light colors from row 127,
//  so the atmosphere is evaluated ~32k times per frame instead of per pixel.
// =====================================================================================
#include "/lib/header.glsl"
#include "/lib/atmosphere.glsl"

#ifdef VSH
flat out vec3 sunDir;
flat out vec3 moonDir;
void main() {
    gl_Position = ftransform();
    sunDir  = normalize(mat3(gbufferModelViewInverse) * sunPosition);
    moonDir = -sunDir;
}
#else
flat in vec3 sunDir;
flat in vec3 moonDir;

/* RENDERTARGETS: 4 */
layout(location = 0) out vec4 outLut;

const vec3 MOON_TINT = vec3(0.78, 0.86, 1.0);
const vec3 NIGHT_AIRGLOW = vec3(0.00035, 0.0005, 0.0009);

vec3 sunE()  { return vec3(SUN_ILLUMINANCE); }
vec3 moonE() {
    float phase = abs(float(moonPhase) - 4.0) / 4.0;
    return MOON_ILLUMINANCE * MOON_TINT * (0.25 + 0.75 * phase);
}
vec3 weather(vec3 c, float amount) {
    float l = luminance(c);
    return mix(c, vec3(l) * vec3(0.92, 0.97, 1.03), amount * 0.85) * (1.0 - amount * 0.55);
}

void main() {
    ivec2 px = ivec2(gl_FragCoord.xy);
    if (px.y >= 255) { outLut = vec4(0.0); return; }
#ifdef DIM_END
    // No atmosphere: the sky LUT is unused (sampleSky draws space). One distant star lights
    // the islands with a cold violet-white; the ambient is the faint glow of the galaxy.
    if (px.y != 127)    outLut = vec4(0.0);
    else if (px.x == 0) outLut = vec4(vec3(0.82, 0.78, 1.0) * END_LIGHT_ILLUMINANCE, 1.0);
    else if (px.x == 2) outLut = vec4(vec3(0.020, 0.016, 0.032) * END_SKY_BRIGHTNESS, 1.0);
    else                outLut = vec4(0.0);
    return;
#endif
    bool mieHalf = px.y >= 128;
    if (px.y < 127 || mieHalf) {
        // Both halves trace the same view ray; the Mie half keeps the sun's Mie term, whose
        // sharp phase is applied per pixel in sampleSky().
        vec3 dir = skyLutDir(gl_FragCoord.xy - vec2(0.0, mieHalf ? 128.0 : 0.0));
        vec3 mie;
        vec3 sky = atmoScatterEx(dir, sunDir, sunE(), moonDir, moonE(), SKY_SAMPLES, true, mie) + NIGHT_AIRGLOW;
        outLut = vec4(weather(mieHalf ? mie : sky, rainStrength), 1.0);
        return;
    }

    vec3 ro = vec3(0.0, R_PLANET + observerHeight(), 0.0);
    if (px.x == 0) {
        vec3 c = sunE() * atmoTransmittance(ro, sunDir, 16);
        outLut = vec4(c * (1.0 - rainStrength * 0.85), 1.0);
    } else if (px.x == 1) {
        vec3 c = moonE() * atmoTransmittance(ro, moonDir, 16);
        outLut = vec4(c * (1.0 - rainStrength * 0.85), 1.0);
    } else if (px.x == 2) {
        // Cosine-weighted mean sky radiance over the upper hemisphere: diffuse = albedo * this.
        vec3 sum = vec3(0.0);
        const int N = 32;
        for (int i = 0; i < N; i++) {
            vec2 u = r2(float(i));
            float r = sqrt(u.x), phi = TAU * u.y;
            vec3 d = vec3(r * cos(phi), sqrt(1.0 - u.x), r * sin(phi));
            sum += atmoScatter(d, sunDir, sunE(), moonDir, moonE(), 8);
        }
        vec3 amb = sum / float(N) + NIGHT_AIRGLOW;
        outLut = vec4(weather(amb, rainStrength) , 1.0);
    } else {
        outLut = vec4(0.0);
    }
}
#endif
