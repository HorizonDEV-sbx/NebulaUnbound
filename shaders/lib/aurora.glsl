// =====================================================================================
//  Aurora borealis.
//
//  Real aurorae are thin vertical sheets of glowing gas, 100-300 km up, whose footprint on
//  the ground is a long folded line. We march the view ray through that height range:
//  at each height the ray crosses a horizontal plane at p = rd.xz / rd.y * h, and the sheet
//  is "on" where a slowly warped 2D field crosses a threshold. Because the footprint is the
//  same at every height, the result is a curtain that hangs vertically, with rays along it.
//
//  Emission only (the gas is transparent):
//    bottom edge : sharp, bright green  (atomic oxygen 557.7 nm, ~100-150 km)
//    upper part  : fading into red / magenta (oxygen 630 nm + nitrogen, 200 km+)
//  Activity changes per Minecraft day (hash of worldDay) and with AURORA_FREQUENCY.
// =====================================================================================
#ifndef AURORA_GLSL
#define AURORA_GLSL

// 0..1 strength of tonight's aurora.
float auroraActivity() {
    float h = hash12(vec2(float(worldDay) * 0.731, 17.3));
    const float thresholds[4] = float[4](0.85, 0.55, 0.25, -1.0);
    float th = thresholds[clamp(AURORA_FREQUENCY, 0, 3)];
    return h > th ? mix(0.45, 1.0, saturate((h - th) / max(1.0 - th, 1e-3))) : 0.0;
}

// Visibility of the aurora given the sun direction: dark sky, no rain.
float auroraVisibility(vec3 sunDir) {
#ifdef DIM_END
    return 0.0;
#else
    return smoothstep(-0.04, -0.16, sunDir.y) * (1.0 - rainStrength) * auroraActivity();
#endif
}

// Smooth value noise on the noise texture (bilinear), 0..1.
float auroraNoise(vec2 p) { return noise2D(p); }

// Curtain density at a horizontal position (in "aurora units": 1 = bottom height).
float auroraCurtain(vec2 p, float t) {
    // Large, slow folds of the curtain line.
    vec2 q = p * 1.6;
    vec2 warp = vec2(auroraNoise(q * 0.7 + vec2(t * 0.6, 0.0)), auroraNoise(q * 0.7 + vec2(41.0, -t * 0.4))) - 0.5;
    q += warp * 4.0;
    float f = auroraNoise(q * 0.45 + vec2(0.0, t * 0.25)) * 0.8 + auroraNoise(q * 1.2 + 9.0) * 0.2;
    // The sheet: a thin band around an iso-line of the field, with a soft glow around it.
    float e = abs(f - 0.5);
    float sheet = exp(-e * 45.0) + 0.25 * exp(-e * 12.0);
    // Fine vertical rays along the sheet, drifting sideways.
    float rays = auroraNoise(q * 9.0 + vec2(t * 3.0, 0.0));
    rays = 0.35 + 0.65 * rays * rays;
    // Patchiness: whole sections brighten and fade.
    float patches = smoothstep(0.25, 0.75, auroraNoise(p * 0.6 + vec2(-t * 0.15, 3.0)));
    return sheet * rays * patches;
}

// Emitted radiance along a view direction (player space). `quality` scales the step count.
vec3 skyAurora(vec3 rd, vec3 sunDir, float dither, int steps) {
    float vis = auroraVisibility(sunDir);
    if (vis <= 0.0 || rd.y <= 0.0) return vec3(0.0);
    float t = frameTimeCounter * 0.05 * AURORA_SPEED;
    // Earth curvature: low rays reach the layer much farther away than a flat plane says.
    float yc = rd.y + 0.06;
    vec3 sum = vec3(0.0);
    for (int i = 0; i < steps; i++) {
        float s = (float(i) + dither) / float(steps);       // 0 = bottom edge, 1 = top
        float h = 1.0 + 1.1 * s;
        vec2 p = rd.xz / yc * h * 0.35;
        float c = auroraCurtain(p, t);
        // Brightness profile: sharp lower edge, long fade upwards.
        float prof = smoothstep(0.0, 0.05, s) * exp(-s * 2.6);
        vec3 col = mix(vec3(0.12, 1.0, 0.38), vec3(0.85, 0.12, 0.55), smoothstep(0.18, 0.75, s));
        col = mix(col, vec3(0.25, 0.55, 1.0), 0.15 * smoothstep(0.0, 0.08, 0.08 - s)); // blue-violet fringe at the bottom
        sum += col * c * prof;
    }
    sum *= 1.0 / float(steps);
    // Extinction near the horizon and a little airglow-like haze from the curtains.
    float horizon = smoothstep(0.0, 0.18, rd.y);
    return sum * horizon * vis * AURORA_BRIGHTNESS * 0.35;
}

#endif
