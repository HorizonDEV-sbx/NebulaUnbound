// =====================================================================================
//  Volumetric cumulus clouds. Ray-marched slab, energy-conserving integration,
//  dual-lobe phase, Beer-powder, and Hillaire-style multi-scattering octaves.
//  Rendered at quarter resolution (composite1) and upsampled + TAA'd afterwards.
// =====================================================================================
#ifndef CLOUDS_GLSL
#define CLOUDS_GLSL

vec3 cloudWind() { return vec3(1.0, 0.0, 0.35) * frameTimeCounter * CLOUD_SPEED * 8.0; }

float cloudDensity(vec3 wp, bool detail) {
    float h = (wp.y - CLOUD_ALTITUDE) / CLOUD_THICKNESS;
    if (h < 0.0 || h > 1.0) return 0.0;
    vec3 p = (wp + cloudWind()) * 0.0016;

    // Base shape: 3-octave fbm, stretched horizontally.
    float n = noise3D(p * vec3(1.0, 1.6, 1.0)) * 0.55
            + noise3D(p * 2.3 + 3.1) * 0.30
            + noise3D(p * 5.1 + 7.7) * 0.15;

    // Cumulus profile: flat bottom, rounded top that shrinks with height.
    float profile = smoothstep(0.0, 0.12, h) * smoothstep(1.0, 0.35, h);
    float coverage = CLOUD_COVERAGE + rainStrength * 0.3;
    float d = saturate((n * profile - (1.0 - coverage)) / max(coverage, 0.05));

    if (detail && d > 0.0) {
        // Erode edges with high-frequency noise; more erosion near the bottom (wispy bases).
        float e = noise3D(p * 14.0 - cloudWind() * 0.004);
        d = saturate(d - e * 0.35 * (1.0 - d) * (1.2 - h));
    }
    return d;
}

float cloudPhase(float mu) {
    return mix(phaseHG(mu, 0.8), phaseHG(mu, -0.25), 0.3);
}

// Returns rgb = in-scattered radiance, a = transmittance.
vec4 renderClouds(vec3 rd, float maxDist, vec3 lightDir, vec3 lightE, vec3 ambient, float dither) {
    float camY = cameraPosition.y;
    float bot = CLOUD_ALTITUDE, top = CLOUD_ALTITUDE + CLOUD_THICKNESS;
    if (abs(rd.y) < 1e-4) return vec4(0.0, 0.0, 0.0, 1.0);
    float ta = (bot - camY) / rd.y, tb = (top - camY) / rd.y;
    float t0 = max(min(ta, tb), 0.0), t1 = max(ta, tb);
    if (t1 <= 0.0 || t0 > maxDist) return vec4(0.0, 0.0, 0.0, 1.0);
    t1 = min(min(t1, t0 + 6000.0), maxDist);
    if (t0 > 40000.0) return vec4(0.0, 0.0, 0.0, 1.0);

    const float SIGMA = 0.075;             // extinction per block at density 1
    float stepLen = (t1 - t0) / float(CLOUD_STEPS);
    float t = t0 + stepLen * dither;
    float mu = dot(rd, lightDir);
    vec3 scatter = vec3(0.0);
    float T = 1.0;

    for (int i = 0; i < CLOUD_STEPS; i++, t += stepLen) {
        vec3 wp = cameraPosition + rd * t;
        float d = cloudDensity(wp, true);
        if (d < 0.002) continue;

        // Light march towards the sun with growing steps (captures self-shadowing at all scales).
        float od = 0.0, ls = 18.0;
        vec3 lp = wp;
        for (int j = 0; j < CLOUD_LIGHT_STEPS; j++) {
            lp += lightDir * ls;
            od += cloudDensity(lp, false) * ls;
            ls *= 1.8;
        }
        float h = saturate((wp.y - bot) / CLOUD_THICKNESS);
        float sigmaE = d * SIGMA;

        // Multi-scattering: sum of octaves with attenuated extinction and flattened phase.
        vec3 sunL = vec3(0.0);
        float a = 1.0, b = 1.0, c = 1.0;
        for (int k = 0; k < 3; k++) {
            sunL += a * exp(-od * SIGMA * b) * mix(0.0795775, cloudPhase(mu), c);
            a *= 0.5; b *= 0.4; c *= 0.5;
        }
        float powder = 1.0 - exp(-sigmaE * 40.0);         // dark edges facing the sun
        vec3 Ls = lightE * sunL * mix(1.0, powder, 0.6) + ambient * (0.35 + 0.65 * h);

        float stepT = exp(-sigmaE * stepLen);
        scatter += T * Ls * (1.0 - stepT);                // ∫ σs·L·T dt with σs = σe (albedo ~1)
        T *= stepT;
        if (T < 0.02) break;
    }
    // Fade toward the horizon so the cloud layer melts into the atmosphere.
    float fade = exp(-t0 * 0.00006) * smoothstep(0.0, 0.04, abs(rd.y));
    return vec4(scatter * fade, mix(1.0, T, fade));
}

#endif
