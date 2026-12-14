// =====================================================================================
//  Shadows: distorted shadow map + PCSS (contact-hardening) + colored translucent shadows.
//  The SAME distortion function is used by shadow.vsh — never change one without the other.
// =====================================================================================
#ifndef SHADOWS_GLSL
#define SHADOWS_GLSL

float shadowDistortFactor(vec2 ndcXY) {
    return length(ndcXY) * SHADOW_DISTORTION + (1.0 - SHADOW_DISTORTION);
}
vec3 distortShadowNDC(vec3 p) {
    return vec3(p.xy / shadowDistortFactor(p.xy), p.z * 0.2);
}

// With voxelization on, the bottom quarter of the shadow map stores the voxel world
// (see voxel.glsl). The shadow itself is squeezed vertically into the top 3/4.
#ifdef NU_VOXELIZE
  #define SHADOW_MAP_Y_SCALE 0.75
#else
  #define SHADOW_MAP_Y_SCALE 1.0
#endif
const vec2 SHADOW_UV_SCALE = vec2(1.0, SHADOW_MAP_Y_SCALE);
// Distorted shadow NDC -> the NDC actually rasterized / sampled.
vec3 shadowNdcToMap(vec3 ndc) { ndc.y = ndc.y * SHADOW_MAP_Y_SCALE + (1.0 - SHADOW_MAP_Y_SCALE); return ndc; }
// Distorted shadow NDC -> shadow texture coordinates.
vec3 shadowNdcToUV(vec3 ndc) { return shadowNdcToMap(ndc) * 0.5 + 0.5; }
bool outsideShadowMap(vec3 ndc) { return any(greaterThan(abs(ndc.xy), vec2(0.996))); }

// player space -> shadow clip (undistorted). Ortho projection, so no divide.
vec3 playerToShadowClip(vec3 playerPos) {
    vec3 sv = mat3(shadowModelView) * playerPos + shadowModelView[3].xyz;
    return vec3(shadowProjection[0][0], shadowProjection[1][1], shadowProjection[2][2]) * sv + shadowProjection[3].xyz;
}

// Normal-offset bias in player space, sized from the (distorted) shadow texel footprint.
vec3 shadowBiasedPos(vec3 playerPos, vec3 geoNormal, float NdotL) {
    vec3 clip = playerToShadowClip(playerPos);
    float f = shadowDistortFactor(clip.xy);
    float texelWorld = (2.0 * shadowDistance / float(shadowMapResolution)) * f;
    return playerPos + geoNormal * texelWorld * (0.8 + 1.6 * (1.0 - NdotL));
}

struct ShadowResult {
    vec3  light;      // visibility * colored transmission
    float thickness;  // blocks between receiver and the first occluder (for SSS)
};

// Convert a shadow-texture depth delta to blocks.
float shadowDepthToBlocks(float dz) { return dz * 2.0 / 0.2 / abs(shadowProjection[2][2]); }

ShadowResult computeShadow(vec3 playerPos, vec3 geoNormal, float NdotL, float dither, bool wantThickness) {
    ShadowResult r; r.light = vec3(1.0); r.thickness = 0.0;

    vec3 clip = playerToShadowClip(shadowBiasedPos(playerPos, geoNormal, NdotL));
    float f = shadowDistortFactor(clip.xy);
    vec3 ndc = distortShadowNDC(clip);
    if (outsideShadowMap(ndc)) return r;
    vec3 sp = shadowNdcToUV(ndc);

    float phi = dither * TAU;
    // Max penumbra search radius in shadow UV: ~2 blocks of world-space blur, shrunk by distortion.
    float blocksToUV = shadowProjection[0][0] * 0.5 / f;
    float searchR = 1.5 * blocksToUV * SUN_ANGULAR_SIZE;

    // --- 1. Blocker search (raw depth, includes translucent occluders)
    float blockerSum = 0.0; int blockers = 0;
    for (int i = 0; i < SHADOW_BLOCKER_SAMPLES; i++) {
        vec2 o = vogelDisk(i, SHADOW_BLOCKER_SAMPLES, phi) * searchR * SHADOW_UV_SCALE;
        float d = texture(shadowtex0, sp.xy + o).r;
        if (d < sp.z) { blockerSum += d; blockers++; }
    }
    if (blockers == 0) return r;
    float avgBlocker = blockerSum / float(blockers);
    float distBlocks = shadowDepthToBlocks(sp.z - avgBlocker);
    if (wantThickness) r.thickness = distBlocks;

    // --- 2. Penumbra estimate: width grows linearly with receiver-occluder distance (sun = area light)
    float penumbraBlocks = distBlocks * tan(0.0047 * SUN_ANGULAR_SIZE) * 6.0 + 0.04;
    float texel = 1.0 / float(shadowMapResolution);
    float radius = clamp(penumbraBlocks * blocksToUV, texel * 0.75, searchR);

    // --- 3. PCF with hardware comparison on opaque-only depth (shadowtex1)
    float vis = 0.0;
    for (int i = 0; i < SHADOW_FILTER_SAMPLES; i++) {
        vec2 o = vogelDisk(i, SHADOW_FILTER_SAMPLES, phi + 1.3) * radius * SHADOW_UV_SCALE;
        vis += texture(shadowtex1, vec3(sp.xy + o, sp.z));
    }
    vis /= float(SHADOW_FILTER_SAMPLES);
    r.light = vec3(vis);

#ifdef COLORED_SHADOWS
    // --- 4. Translucent tint: opaque says lit but full depth says blocked -> light passed through glass/water
    if (vis > 0.0) {
        float tVis = 0.0; vec3 tint = vec3(0.0);
        for (int i = 0; i < 4; i++) {
            vec2 o = vogelDisk(i, 4, phi + 2.1) * radius * SHADOW_UV_SCALE;
            float d0 = texture(shadowtex0, sp.xy + o).r;
            tVis += step(sp.z, d0);
            tint += texture(shadowcolor0, sp.xy + o).rgb;
        }
        tVis *= 0.25; tint *= 0.25;
        r.light = vis * mix(tint, vec3(1.0), tVis);
    }
#endif
    return r;
}

// Cheap single-tap lookup used by volumetrics (hardware filtered, + colored tint).
vec3 shadowSimple(vec3 playerPos) {
    vec3 ndc = distortShadowNDC(playerToShadowClip(playerPos));
    vec3 sp = shadowNdcToUV(ndc);
    if (outsideShadowMap(ndc) || sp.z >= 1.0) return vec3(1.0);
    float o = texture(shadowtex1, sp);
#ifdef COLORED_SHADOWS
    float t = step(sp.z, texture(shadowtex0, sp.xy).r);
    return o * mix(texture(shadowcolor0, sp.xy).rgb, vec3(1.0), t);
#else
    return vec3(o);
#endif
}

#endif
