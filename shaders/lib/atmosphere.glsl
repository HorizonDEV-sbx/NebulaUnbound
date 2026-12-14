// =====================================================================================
//  Physically based atmosphere: Rayleigh + Mie (Cornette-Shanks) + ozone absorption.
//  Single scattering, ray-marched, plus a cheap isotropic multiple-scattering term.
//  Evaluated ONCE per frame into a 256x127 sky-view LUT (prepare pass), never per pixel.
// =====================================================================================
#ifndef ATMOSPHERE_GLSL
#define ATMOSPHERE_GLSL
#include "/lib/noise.glsl"
#include "/lib/space.glsl"
#include "/lib/aurora.glsl"

const float R_PLANET = 6371e3;
const float R_ATMOS  = 6471e3;
const vec3  BETA_R   = vec3(5.802e-6, 13.558e-6, 33.1e-6);   // Rayleigh scattering (m^-1)
const float BETA_M_S = 3.996e-6;                              // Mie scattering
const float BETA_M_E = 4.440e-6;                              // Mie extinction
const vec3  BETA_O   = vec3(0.650e-6, 1.881e-6, 0.085e-6);    // Ozone absorption
const float H_R = 8000.0, H_M = 1200.0;
const float MIE_G = 0.78;

// Observer height in metres: Minecraft sea level (63) = 50 m above "ground".
float observerHeight() { return max(cameraPosition.y - 63.0, 0.0) + 50.0; }

vec2 raySphere(vec3 ro, vec3 rd, float r) {
    float b = dot(ro, rd);
    float c = dot(ro, ro) - r * r;
    float d = b * b - c;
    if (d < 0.0) return vec2(-1.0);
    d = sqrt(d);
    return vec2(-b - d, -b + d);
}

vec3 atmoDensity(float h) {
    return vec3(exp(-h / H_R), exp(-h / H_M), max(0.0, 1.0 - abs(h - 25000.0) / 15000.0));
}
vec3 atmoExtinction(vec3 dens) { return BETA_R * dens.x + BETA_M_E * dens.y + BETA_O * dens.z; }

float phaseRayleigh(float mu) { return 0.0596831 * (1.0 + mu * mu); }  // 3/(16π)
float phaseHG(float mu, float g) {
    float g2 = g * g;
    return 0.0795775 * (1.0 - g2) / pow(1.0 + g2 - 2.0 * g * mu, 1.5); // 1/(4π)
}
float phaseCS(float mu, float g) { // Cornette-Shanks: better forward peak than HG for Mie
    float g2 = g * g;
    return 0.1193662 * (1.0 - g2) * (1.0 + mu * mu) / ((2.0 + g2) * pow(1.0 + g2 - 2.0 * g * mu, 1.5));
}

// Aerosol phase for the sun: the broad Cornette-Shanks lobe plus a narrow, strong forward lobe.
// That narrow lobe is the bright aureole you see around the real sun on a hazy day.
float sunMiePhase(float mu) {
    return mix(phaseCS(mu, MIE_G), phaseHG(mu, 0.97), 0.06 + 0.10 * rainStrength);
}

// Transmittance from `pos` to the top of the atmosphere along `dir`.
vec3 atmoTransmittance(vec3 pos, vec3 dir, int steps) {
    if (raySphere(pos, dir, R_PLANET).x > 0.0) return vec3(0.0); // occluded by the planet
    float tMax = raySphere(pos, dir, R_ATMOS).y;
    float dt = tMax / float(steps);
    vec3 od = vec3(0.0);
    for (int i = 0; i < steps; i++) {
        vec3 p = pos + dir * (dt * (float(i) + 0.5));
        od += atmoDensity(length(p) - R_PLANET);
    }
    return exp(-atmoExtinction(od * dt));
}

// In-scattered radiance along a view ray, from the sun and the moon.
// splitSunMie: the sun's Mie term is returned WITHOUT its phase in sunMieOut and left out of the
// result. The phase (a very sharp forward peak) is then applied per pixel in sampleSky(): a 256x127
// LUT is far too coarse to hold it, which made the halo around the sun look blocky.
vec3 atmoScatterEx(vec3 rd, vec3 sunDir, vec3 sunE, vec3 moonDir, vec3 moonE, int steps, bool splitSunMie, out vec3 sunMieOut) {
    vec3 ro = vec3(0.0, R_PLANET + observerHeight(), 0.0);
    float tMax = raySphere(ro, rd, R_ATMOS).y;
    vec2 tp = raySphere(ro, rd, R_PLANET);
    if (tp.x > 0.0) tMax = tp.x;

    // Exponential step distribution: dense near the observer where density is highest.
    vec3 sR = vec3(0.0), sM = vec3(0.0), mR = vec3(0.0), mM = vec3(0.0), msum = vec3(0.0);
    vec3 od = vec3(0.0);
    float tPrev = 0.0;
    for (int i = 0; i < steps; i++) {
        float t = tMax * sqr((float(i) + 0.5) / float(steps));
        float dt = t - tPrev; tPrev = t;
        vec3 p = ro + rd * t;
        vec3 dens = atmoDensity(length(p) - R_PLANET) * dt;
        od += dens;
        vec3 T = exp(-atmoExtinction(od));
        vec3 Ts = atmoTransmittance(p, sunDir, 4);
        vec3 Tm = atmoTransmittance(p, moonDir, 3);
        sR += dens.x * T * Ts; sM += dens.y * T * Ts;
        mR += dens.x * T * Tm; mM += dens.y * T * Tm;
        msum += (BETA_R * dens.x + BETA_M_S * dens.y) * T;
    }
    float muS = dot(rd, sunDir), muM = dot(rd, moonDir);
    sunMieOut = sunE * BETA_M_S * sM;
    vec3 sky  = sunE  * BETA_R * sR * phaseRayleigh(muS);
    if (!splitSunMie) sky += sunMieOut * sunMiePhase(muS);
         sky += moonE * (BETA_R * mR * phaseRayleigh(muM) + BETA_M_S * mM * phaseCS(muM, MIE_G));
    // Multiple scattering approximation: light already scattered once, re-scattered isotropically.
    float sunUp = saturate(sunDir.y * 4.0 + 0.3), moonUp = saturate(moonDir.y * 4.0 + 0.3);
    sky += msum * (sunE * sunUp + moonE * moonUp) * (0.08 / PI);
    return sky;
}
vec3 atmoScatter(vec3 rd, vec3 sunDir, vec3 sunE, vec3 moonDir, vec3 moonE, int steps) {
    vec3 unused;
    return atmoScatterEx(rd, sunDir, sunE, moonDir, moonE, steps, false, unused);
}

// ---------------------------------------------------------------- Sky-view LUT mapping
// u = azimuth, v = elevation with sqrt warp so the horizon gets most texels.
vec2 skyLutUV(vec3 dir) {
    float u = atan(dir.z, dir.x) / TAU + 0.5;
    float el = asin(clamp(dir.y, -1.0, 1.0));
    float v = 0.5 + 0.5 * sign(el) * sqrt(abs(el) / HALF_PI);
    return vec2(u, (v * 126.0 + 0.5) / 256.0);      // lower half of the 256x256 colortex4
}
vec3 skyLutDir(vec2 fragCoord) {
    float u = fragCoord.x / 256.0;
    float v = (floor(fragCoord.y)) / 126.0;
    float s = v * 2.0 - 1.0;
    float el = sign(s) * s * s * HALF_PI;
    float az = (u - 0.5) * TAU;
    return vec3(cos(el) * cos(az), sin(el), cos(el) * sin(az));
}
// Sky radiance = LUT (Rayleigh, moon, multiple scattering) + the sun's Mie term from the upper half of colortex4,
// with the sharp Mie phase evaluated per pixel.
vec3 sampleSky(vec3 dirPlayer) {
#ifdef DIM_END
    return spaceBackground(dirPlayer);
#endif
    // Below the horizon the LUT holds rays that hit the planet: a flat dark-grey "ground" that
    // shows up as a hard grey band wherever the world ends. Minecraft has no real ground out
    // there, so we continue the horizon haze downward instead, darkening it gently.
    float below = saturate(-dirPlayer.y);
    vec3 d = dirPlayer;
    if (d.y < 0.002) d = normalize(vec3(d.x, 0.002, d.z));
    vec2 uv = skyLutUV(d);
    vec3 sunDirW = normalize(mat3(gbufferModelViewInverse) * sunPosition);
    vec3 mie = textureLod(colortex4, uv + vec2(0.0, 0.5), 0.0).rgb;   // Mie half
    vec3 sky = textureLod(colortex4, uv, 0.0).rgb + mie * sunMiePhase(dot(dirPlayer, sunDirW));
    return sky * mix(1.0, 0.55, smoothstep(0.0, 0.6, below));
}

// Setting-sun radiance: a few stops above the sky around it, so its colour survives.
float lowLimit(vec3 sunDir) { return 7.0 * maxOf(sampleSky(sunDir)); }

// Sun / moon / stars drawn on top of the LUT for direct sky views (never in reflections' rough lobes).
vec3 skyCelestial(vec3 rd, vec3 sunDir, vec3 moonDir, vec3 sunE, vec3 moonE) {
    vec3 c = vec3(0.0);
    // Angular distance from the sun's centre (small-angle form, precise near the disc).
    // Angular offset from the sun's centre in a local frame (horizontal / vertical).
    // Near the horizon atmospheric refraction lifts the lower limb more than the upper one,
    // flattening the disc to ~80% of its width: the classic squashed sunset sun.
    vec3 vAxis = vec3(0.0, 1.0, 0.0) - sunDir * sunDir.y;
    vAxis = dot(vAxis, vAxis) > 1e-6 ? normalize(vAxis) : vec3(1.0, 0.0, 0.0);
    vec3 hAxis = cross(sunDir, vAxis);
    vec3 o = rd - sunDir;
    float squash = mix(1.25, 1.0, smoothstep(0.0, 0.12, sunDir.y));
    float ang = length(vec2(dot(o, hAxis), dot(o, vAxis) * squash));
    if (dot(rd, sunDir) < 0.0) ang = 10.0;
    float sunR = 0.00465 * SUN_ANGULAR_SIZE * 1.3;         // real sun radius is 0.00465 rad
    float pixelAng = 2.0 / (gbufferProjection[1][1] * viewHeight);
    float r = ang / sunR;
    if (r < 1.0 + pixelAng / sunR) {
        // Coverage-based edge: exactly ~1 pixel of anti-aliasing at any FOV or resolution.
        float edge = saturate((sunR - ang) / pixelAng + 0.5);
        // Limb darkening (linear law, per channel): the edge is darker AND warmer than the centre.
        float muL = sqrt(max(1.0 - r * r, 0.0));
        vec3 limb = 1.0 - vec3(0.42, 0.55, 0.70) * (1.0 - muL);
        // ~1500x the illuminance is enough to saturate after exposure without overflowing RGBA16F
        // or blowing out the bloom.
        // High sun: several stops over the sky, so it clips to pure white like in any photo
        // (the lens glare in `final` then forms the round overexposed core; a brighter disc
        // only turns into square blocks in the bloom mips).
        // Setting sun: the atmosphere dims it by orders of magnitude. Keep it only a few
        // stops above the surrounding sky so its orange/red colour survives the tonemapper,
        // the way a sunset looks to the eye and in a well-exposed photo.
        vec3 tint = sunE / max(maxOf(sunE), 1e-6);
        float lowL = lowLimit(sunDir);
        float highL = max(maxOf(sunE) * 6.0, lowLimit(sunDir));
        float L = mix(lowL, highL, smoothstep(0.015, 0.2, sunDir.y));
        c += tint * L * limb * edge;
    }
    float moonCos = cos(0.0055 * 1.4);
    float mm = dot(rd, moonDir);
    if (mm > moonCos) {
        float phase = abs(float(moonPhase) - 4.0) / 4.0;         // 0 = new, 1 = full
        c += moonE * 1200.0 * (0.15 + 0.85 * phase) * smoothstep(moonCos, moonCos + 1e-5, mm);
    }
    // Stars: hashed cells on a cube-ish grid, twinkle, fade with daylight.
    float night = saturate(-sunDir.y * 6.0) * (1.0 - rainStrength);
    if (night > 0.0 && rd.y > 0.0) {
        vec3 p = rd * 280.0;
        vec3 cell = floor(p);
        float h = hash12(cell.xz + cell.y * 17.13);
        if (h > 0.9975) {
            float d = length(fract(p) - 0.5);
            float tw = 0.7 + 0.3 * sin(frameTimeCounter * 3.0 + h * 400.0);
            c += vec3(0.75, 0.85, 1.0) * smoothstep(0.35, 0.0, d) * tw * night * 0.08 * (h - 0.9975) * 400.0;
        }
    }
    return c;
}

#endif
