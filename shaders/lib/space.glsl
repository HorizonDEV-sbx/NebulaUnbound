// =====================================================================================
//  The End: open space.
//    spaceBackground : near-black sky with a galaxy band, dust lanes and faint nebulae
//                      (also used for reflections and GI misses, so it stays cheap)
//    spaceCelestial  : stars of different temperatures and Saturn with its rings,
//                      drawn only for direct sky views
//
//  Saturn is ray traced analytically: an oblate sphere (flattening 0.9) and a ring plane
//  through its centre, lit by a distant star. Rings cast their shadow on the planet, the
//  planet casts its shadow on the rings, and the rings are see-through where thin
//  (C ring, Cassini division, Encke gap).
// =====================================================================================
#ifndef SPACE_GLSL
#define SPACE_GLSL

const vec3  GALAXY_NORMAL  = vec3(0.3627, 0.8462, -0.3906);   // normalize(0.35, 0.82, -0.38)
const vec3  SATURN_DIR     = vec3(-0.4588, 0.3263, -0.8265);  // normalize(-0.45, 0.32, -0.81)
const float SATURN_RADIUS  = 0.105;                           // angular radius, radians
const vec3  SATURN_POLE    = vec3(0.0834, 0.6894, 0.7196);    // spin axis: rings open ~24 deg towards us
const vec3  SATURN_SUN     = vec3(-0.4316, 0.0551, 0.9004);   // star lighting it: gibbous, ~58 deg phase
const float SATURN_FLAT    = 0.9;

float spaceFbm(vec3 p) {
    float a = 0.5, s = 0.0;
    for (int i = 0; i < 4; i++) { s += a * noise3D(p); p = p * 2.03 + 11.7; a *= 0.5; }
    return s;
}

vec3 spaceBackground(vec3 rd) {
    float b = dot(rd, GALAXY_NORMAL);
    float band = exp(-b * b * 40.0);                     // thin disc seen edge-on
    float halo = exp(-b * b * 6.0);
    // Galactic core: a warm bulge in one direction along the band.
    vec3 coreDir = normalize(cross(GALAXY_NORMAL, vec3(0.0, 0.0, 1.0)));
    float core = exp(-sqr(length(rd - coreDir)) * 3.0);
    float n  = spaceFbm(rd * 5.0);
    float n2 = spaceFbm(rd * 11.0 + 5.0);
    float grain = noise3D(rd * 90.0) * noise3D(rd * 170.0 + 3.0);   // unresolved star clouds
    // Galaxy light: blue-white disc, golden bulge, broken by dark dust lanes along the middle.
    vec3 galaxyCol = mix(vec3(0.70, 0.80, 1.0), vec3(1.0, 0.78, 0.52), core);
    float galaxy = (band * (0.5 + 1.6 * grain) * (0.6 + 0.8 * n) + halo * 0.12) * (1.0 + 2.5 * core);
    galaxy *= 1.0 - 0.85 * smoothstep(0.42, 0.62, n2) * exp(-b * b * 120.0);
    // Emission nebulae: magenta (hydrogen) and teal (oxygen) clouds near the disc.
    float nm = smoothstep(0.55, 0.85, n);
    vec3 neb = mix(vec3(0.9, 0.15, 0.55), vec3(0.1, 0.6, 0.75), smoothstep(0.35, 0.65, n2)) * nm * nm * (0.2 + halo);
    // Levels of a long-exposure photo at the exposure of lit End terrain (~2x).
    vec3 c = vec3(0.0010, 0.0008, 0.0020) + galaxyCol * galaxy * 0.03 + neb * 0.035;
    return c * END_SKY_BRIGHTNESS;
}

vec3 spaceStars(vec3 rd) {
    vec3 c = vec3(0.0);
    float b = dot(rd, GALAXY_NORMAL);
    float density = 0.9965 - 0.0025 * exp(-b * b * 14.0);   // more stars along the galaxy
    for (int layer = 0; layer < 2; layer++) {
        float scale = layer == 0 ? 220.0 : 480.0;
        vec3 p = rd * scale;
        vec3 cell = floor(p);
        float h = hash12(cell.xz + cell.y * 17.13 + float(layer) * 91.7);
        if (h > density) {
            vec3 jitter = vec3(hash12(cell.xy + 3.1), hash12(cell.yz + 7.7), hash12(cell.zx + 1.3)) * 0.6 + 0.2;
            float d = length(fract(p) - jitter);
            float k = (h - density) / (1.0 - density);           // 0..1 brightness rank
            vec3 tint = blackbody(mix(3200.0, 11000.0, hash12(cell.xy * 1.7 + cell.z)));
            tint /= max(maxOf(tint), 1e-3);
            c += tint * smoothstep(0.3, 0.0, d) * (0.02 + 0.5 * k * k * k) * (layer == 0 ? 1.0 : 0.4);
        }
    }
    return c * END_SKY_BRIGHTNESS;
}

// Ring optical depth profile, r in planet radii.
float saturnRingDensity(float r) {
    if (r < 1.24 || r > 2.27) return 0.0;
    float d;
    if (r < 1.53)      d = 0.12 + 0.08 * smoothstep(1.24, 1.53, r);            // C ring: faint
    else if (r < 1.95) d = 0.85;                                             // B ring: dense
    else if (r < 2.03) d = 0.04;                                             // Cassini division
    else               d = 0.55 * (1.0 - smoothstep(2.20, 2.215, r) * smoothstep(2.225, 2.21, r)); // A ring + Encke gap
    // Ringlets.
    d *= 0.75 + 0.25 * sin(r * 260.0) * sin(r * 97.0 + 1.3);
    d *= smoothstep(1.24, 1.27, r) * smoothstep(2.27, 2.24, r);
    return saturate(d);
}

vec3 saturnAlbedo(float lat, float lon) {
    // Latitude bands of cream, butterscotch and pale ochre; bluish-grey polar caps.
    float bands = sin(lat * 23.0) * 0.5 + sin(lat * 57.0 + 1.7) * 0.3 + sin(lat * 131.0) * 0.2;
    bands += (noise2D(vec2(lat * 160.0, lon * 6.0)) - 0.5) * 0.5;
    vec3 a = mix(vec3(0.80, 0.70, 0.50), vec3(0.93, 0.86, 0.68), saturate(bands * 0.5 + 0.5));
    a = mix(a, vec3(0.62, 0.48, 0.32), smoothstep(0.35, 0.6, abs(bands)) * 0.35);
    a = mix(a, vec3(0.55, 0.62, 0.68), smoothstep(0.75, 0.92, abs(lat)));
    return a;
}

// Returns radiance in rgb and coverage (how much of the background it hides) in a.
vec4 spaceSaturn(vec3 rd) {
    // Local frame: y = spin axis.
    vec3 Y = SATURN_POLE;
    vec3 X = normalize(cross(Y, SATURN_DIR));
    vec3 Z = cross(X, Y);
    float R = sin(SATURN_RADIUS);
    // Camera at the origin, planet centre at SATURN_DIR (distance 1). Work around the centre.
    vec3 o = -vec3(dot(SATURN_DIR, X), dot(SATURN_DIR, Y), dot(SATURN_DIR, Z));
    vec3 d = vec3(dot(rd, X), dot(rd, Y), dot(rd, Z));
    vec3 l = vec3(dot(SATURN_SUN, X), dot(SATURN_SUN, Y), dot(SATURN_SUN, Z));
    vec3 E = vec3(1.0, 0.97, 0.92) * 0.55 * END_SKY_BRIGHTNESS;

    // Oblate planet: scale y so it becomes a sphere of radius R.
    vec3 os = vec3(o.x, o.y / SATURN_FLAT, o.z), ds = vec3(d.x, d.y / SATURN_FLAT, d.z);
    float a = dot(ds, ds), bq = dot(os, ds), cq = dot(os, os) - R * R;
    float disc = bq * bq - a * cq;
    float tP = disc > 0.0 ? (-bq - sqrt(disc)) / a : 1e9;

    // Ring plane y = 0.
    float tR = abs(d.y) > 1e-6 ? -o.y / d.y : -1.0;
    vec3 pr = o + d * tR;
    float ringD = tR > 0.0 ? saturnRingDensity(length(pr.xz) / R) : 0.0;

    vec4 res = vec4(0.0);
    if (tP < 1e8) {
        vec3 ps = os + ds * tP;                         // hit point in sphere space
        vec3 p  = vec3(ps.x, ps.y * SATURN_FLAT, ps.z); // real position
        vec3 n  = normalize(vec3(ps.x, ps.y / SATURN_FLAT, ps.z));
        float NdotL = dot(n, l);
        // Soft terminator from the thick atmosphere.
        float lit = smoothstep(-0.08, 0.25, NdotL) * max(NdotL, 0.0) / max(NdotL, 0.05) * saturate(NdotL + 0.08);
        // Shadow of the rings on the planet.
        float tS = abs(l.y) > 1e-5 ? -p.y / l.y : -1.0;
        if (tS > 0.0) lit *= 1.0 - 0.85 * saturnRingDensity(length((p + l * tS).xz) / R);
        float lat = ps.y / R, lon = atan(ps.z, ps.x);
        vec3 col = saturnAlbedo(lat, lon) * E * lit;
        // Limb: slight darkening and a thin bright haze rim on the day side.
        float mu = saturate(dot(n, -normalize(d)));
        col *= 0.75 + 0.25 * mu;
        col += E * vec3(0.9, 0.85, 0.75) * pow(1.0 - mu, 6.0) * 0.25 * saturate(NdotL + 0.2);
        res = vec4(col, 1.0);
    }
    if (ringD > 0.0 && tR < tP) {
        // Shadow of the planet on the rings.
        vec3 qs = vec3(pr.x, pr.y / SATURN_FLAT, pr.z), ls = vec3(l.x, l.y / SATURN_FLAT, l.z);
        float b2 = dot(qs, ls), c2 = dot(qs, qs) - R * R, a2 = dot(ls, ls);
        float disc2 = b2 * b2 - a2 * c2;
        float shadow = (disc2 > 0.0 && (-b2 - sqrt(disc2)) > 0.0) ? 0.05 : 1.0;
        // Thin icy particles: lit side bright, unlit side glows through faintly.
        float viewSide = sign(d.y) * sign(l.y);           // < 0: we see the lit face
        float ringLight = viewSide < 0.0 ? 0.25 + 0.75 * abs(l.y) : 0.15 * (1.0 - ringD);
        vec3 ringCol = vec3(0.88, 0.80, 0.66) * mix(0.85, 1.1, noise2D(vec2(length(pr.xz) / R * 300.0, 0.5)));
        vec3 rc = ringCol * E * ringLight * shadow;
        res.rgb = mix(res.rgb, rc, ringD);
        res.a = res.a + (1.0 - res.a) * ringD;
    }
    return res;
}

vec3 spaceCelestial(vec3 rd) {
    vec3 c = spaceStars(rd);
#ifdef END_SATURN
    if (dot(rd, SATURN_DIR) > cos(SATURN_RADIUS * 2.6)) {
        vec4 s = spaceSaturn(rd);
        c = c * (1.0 - s.a) + s.rgb;
    }
#endif
    return c;
}

#endif
