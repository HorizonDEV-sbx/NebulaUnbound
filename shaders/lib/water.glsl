// Water: wave height field, normals, optical constants. Shared by gbuffers_water and shadow (caustics).
#ifndef WATER_GLSL
#define WATER_GLSL
#include "/lib/noise.glsl"

// Absorption per block (m^-1). Red dies first -> cold teal deep water.
const vec3 WATER_SIGMA_A = vec3(0.42, 0.075, 0.045);
const vec3 WATER_SIGMA_S = vec3(0.012, 0.018, 0.020);
vec3 waterAbsorption() { return WATER_SIGMA_A * WATER_ABSORPTION; }

// Sum of directional noise octaves. `p` = world xz.
float waterHeight(vec2 p) {
    float t = frameTimeCounter;
    float h = 0.0, amp = 1.0, freq = 0.06;
    vec2 dir = vec2(0.8, 0.6);
    const mat2 rot = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        // Waves travel at ~1 block/s for the largest octave; smaller ripples are slower
        // (deep-water dispersion: speed grows with the square root of the wavelength).
        // Before this the pattern slid at ~4-6 blocks/s, like a river in flood.
        float speed = 0.9 * WATER_SPEED * inversesqrt(freq / 0.06);
        vec2 q = p * freq + dir * t * speed * freq;
        h += (noise2D(q * 8.0) * 2.0 - 1.0) * amp;
        amp *= 0.45; freq *= 2.1; dir = rot * dir;
    }
    return h * 0.12 * WATER_WAVE_HEIGHT;
}

// World-space normal from central differences on the height field.
vec3 waterNormal(vec2 p) {
    const float e = 0.08;
    float h0 = waterHeight(p);
    float hx = waterHeight(p + vec2(e, 0.0));
    float hz = waterHeight(p + vec2(0.0, e));
    return normalize(vec3(h0 - hx, e, h0 - hz));
}

#endif
