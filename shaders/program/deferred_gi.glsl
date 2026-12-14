// =====================================================================================
//  deferred: GLOBAL ILLUMINATION RAYS (1 bounce per frame, unlimited bounces over time)
//
//  For each pixel we shoot cosine-distributed rays from the surface:
//    * The pdf of a cosine-distributed direction is cosθ/π, so the Monte-Carlo estimate of
//      irradiance E = ∫ L cosθ dω  is  E ≈ π · mean(L).  We store mean(L) — the "ambient
//      radiance" — so the lighting pass computes diffuse simply as albedo · mean(L).
//    * A hit returns the radiance of the hit point. When that point was visible last frame
//      we take it from the previous final image (colortex5): it already holds direct light,
//      emissives AND last frame's GI, so bounces accumulate over frames.
//
//  Two tracers:
//    * VOXEL PATH TRACING (phase 2, VOXEL_PATH_TRACING): a DDA through the voxel world built
//      by the shadow pass. Sees geometry behind the camera and off-screen. Hits that were
//      not on screen last frame are shaded from the voxel data: albedo x (sun with shadow
//      map + sky + colored block light). Pixels outside the voxel volume use the
//      screen-space tracer.
//    * SCREEN-SPACE (phase 1): ray march against the depth buffer; misses see the sky,
//      gated by the sky lightmap so caves don't receive sky light through off-screen walls.
//
//  With voxel PT, the candidate then goes through ReSTIR GI (Ouyang et al. 2021):
//  a reservoir per pixel (colortex14 = sample position + W, colortex15 = radiance + M) is
//  resampled with the reprojected reservoir of last frame (temporal reuse) here, and with
//  neighbours in deferred1 (spatial reuse). Many effective samples per pixel for the price
//  of one ray.
// =====================================================================================
#include "/lib/header.glsl"
#include "/lib/atmosphere.glsl"
#include "/lib/brdf.glsl"
#include "/lib/raytrace.glsl"
#ifdef NU_VOXEL_PT
#include "/lib/shadows.glsl"
#include "/lib/voxel.glsl"
#include "/lib/floodfill.glsl"
#include "/lib/restir.glsl"
#endif

#ifdef VSH
out vec2 uv;
flat out vec3 skyAmbient;
flat out float radianceCap;
#ifdef NU_VOXEL_PT
flat out vec3 lightDirP, lightE;
#endif
void main() {
    gl_Position = ftransform();
    uv = gl_MultiTexCoord0.xy;
    skyAmbient = fetchSkyAmbient();
    // Firefly clamp in DISPLAY terms: a hit may be at most ~1.5x white after exposure.
    // A fixed scene-linear cap does nothing at night (exposure ~20x): tiny bright sources
    // like spider eyes, lit by 1 ray per pixel, then spray red noise the denoiser can't fix.
    float e = texelFetch(colortex9, EXPOSURE_TEXEL, 0).r;
    radianceCap = 1.5 / max(e, 1e-3);
#ifdef NU_VOXEL_PT
    lightDirP = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
    lightE = sunAngle < 0.5 ? fetchSunColor() : fetchMoonColor();
#endif
}
#else
in vec2 uv;
flat in vec3 skyAmbient;
flat in float radianceCap;
#ifdef NU_VOXEL_PT
flat in vec3 lightDirP, lightE;
#endif

#ifdef NU_VOXEL_PT
/* RENDERTARGETS: 10,14,15 */
layout(location = 0) out vec4 outGI;
layout(location = 1) out vec4 outResA;
layout(location = 2) out vec4 outResB;
#else
/* RENDERTARGETS: 10 */
layout(location = 0) out vec4 outGI;
#endif

struct GISample {
    vec3  L;      // incoming radiance along the ray
    vec3  pos;    // player-space point the radiance comes from (far point for the sky)
    float ao;     // hit distance / GI_RADIUS, 1 for misses
};

vec3 clampRadiance(vec3 L) { return L * min(1.0, radianceCap / max(maxOf(L), 1e-6)); }

// Radiance of a point if it was on screen (and not occluded) last frame.
bool previousRadiance(vec3 playerPos, out vec3 L) {
    vec3 prev = reprojectPlayer(playerPos);
    L = vec3(0.0);
    if (any(lessThan(prev.xy, vec2(0.0))) || any(greaterThan(prev.xy, vec2(1.0))) || prev.z > 1.0) return false;
    vec3 prevView = mat3(gbufferPreviousModelView) * (playerPos + cameraPosition - previousCameraPosition) + gbufferPreviousModelView[3].xyz;
    float expectedZ = -prevView.z;
    float prevZ = texture(colortex11, prev.xy).r;
    if (abs(prevZ - expectedZ) > expectedZ * 0.04 + 0.1) return false;
    L = textureLod(colortex5, prev.xy, 0.0).rgb;
    return true;
}

GISample traceScreenGI(vec3 viewPos, vec3 originView, vec3 dirView, float skyVis, float dither) {
    GISample s;
    vec3 hit;
    vec3 dirPlayer = mat3(gbufferModelViewInverse) * dirView;
    if (traceScreen(originView, dirView, GI_RADIUS, GI_STEPS, 2, dither, hit)) {
        vec3 hitView = screenToView(vec3(unjitter(hit.xy), hit.z));
        vec3 hitPlayer = viewToPlayer(hitView);
        if (!previousRadiance(hitPlayer, s.L)) s.L = skyAmbient * skyVis * 0.3;   // not visible last frame
        s.pos = hitPlayer;
        s.ao = saturate(length(hitView - viewPos) / GI_RADIUS);
    } else {
        s.L = (dirPlayer.y > 0.0 ? sampleSky(dirPlayer) : skyAmbient * 0.25) * skyVis;   // ground bounce approx
        s.pos = viewToPlayer(originView) + dirPlayer * 512.0;
        s.ao = 1.0;
    }
    return s;
}

#ifdef NU_VOXEL_PT
// Shading of a voxel hit that was not visible last frame.
vec3 shadeVoxelHit(vec3 p, vec3 n, Voxel vx, float skyVis) {
    float NdotL = dot(n, lightDirP);
    vec3 sun = NdotL > 0.0 ? lightE * shadowSimple(p + n * 0.1) * NdotL / PI : vec3(0.0);
    vec3 sky = skyAmbient * skyVis * (0.75 + 0.25 * n.y);
  #ifdef COLORED_BLOCKLIGHT
    vec3 blk = floodBlockLight(p + n * 0.5);
  #else
    vec3 blk = vec3(0.0);
  #endif
    return vx.color * (sun + sky + blk);
}

GISample traceVoxelGI(vec3 originP, vec3 dirP, float skyVis, float skyLm) {
    GISample s;
    float t; vec3 n; Voxel vx;
    if (traceVoxels(originP, dirP, VOXEL_TRACE_STEPS, t, n, vx)) {
        s.pos = originP + dirP * t;
        if (!previousRadiance(s.pos + n * 0.02, s.L)) s.L = shadeVoxelHit(s.pos, n, vx, skyVis);
        s.ao = saturate(t / GI_RADIUS);
    } else {
        // Left the volume (or ran out of steps) without hitting anything: open sky, seen
        // through the real geometry, so the sky lightmap only needs to fade it deep inside.
        s.L = (dirP.y > 0.0 ? sampleSky(dirP) : skyAmbient * 0.25) * mix(skyVis, 1.0, skyLm);
        s.pos = originP + dirP * 512.0;
        s.ao = 1.0;
    }
    return s;
}
#endif

void main() {
    ivec2 px = ivec2(gl_FragCoord.xy);
    vec3 viewPos; bool isDH;
    bool hasSurface = getOpaqueView(uv, viewPos, isDH);
    float depth = texelFetch(depthtex1, px, 0).r;
    vec4 nlm = texelFetch(colortex2, px, 0);
    float skyLm = nlm.a;
#ifdef NU_VOXEL_PT
    outResA = vec4(0.0); outResB = vec4(0.0);
#endif
    if (!hasSurface) { outGI = vec4(0.0, 0.0, 0.0, 1.0); return; }
    // Hand and LODs: no trace, use the sky-occluded ambient term.
    if (isDH || depth < MC_HAND_DEPTH) { outGI = vec4(skyAmbient * sqr(skyLm), 1.0); return; }

    vec3 n    = decodeNormal(nlm.rg);
    vec3 geoN = decodeNormal(texelFetch(colortex12, px, 0).rg);
    vec3 origin = viewPos + geoN * (0.02 + 0.002 * -viewPos.z);
    float skyVis = sqr(skyLm) * skyLm;                // cubic: strong falloff into caves

#ifdef NU_VOXEL_PT
    vec3 posP    = viewToPlayer(viewPos);
    vec3 nP      = mat3(gbufferModelViewInverse) * n;
    vec3 originP = viewToPlayer(origin);
    bool voxelOk = inVoxelVolume(playerToVoxel(originP));

    // ---- 1. One new candidate (cosine sampled)
    vec2 u = vec2(ignT(gl_FragCoord.xy), ignT(gl_FragCoord.yx + 17.0));
    vec3 dir = cosineHemisphere(n, u);
    if (dot(dir, geoN) < 0.0) dir = reflect(dir, geoN);
    vec3 dirP = mat3(gbufferModelViewInverse) * dir;
    GISample s = voxelOk ? traceVoxelGI(originP, dirP, skyVis, skyLm)
                         : traceScreenGI(viewPos, origin, dir, skyVis, ignT(gl_FragCoord.xy + 7.0));
    s.L = clampRadiance(s.L);

    // RIS weight = target / source pdf = (lum(L) cos) / (cos / π)
    Reservoir r = reservoirInit();
    reservoirUpdate(r, s.pos, s.L, luminance(s.L) * PI, 1.0, 0.5);

    // ---- 2. Temporal reuse: last frame's reservoir at the reprojected position
    vec3 prev = reprojectPlayer(posP);
    if (all(greaterThan(prev.xy, vec2(0.0))) && all(lessThan(prev.xy, vec2(1.0)))) {
        vec3 prevView = mat3(gbufferPreviousModelView) * (posP + cameraPosition - previousCameraPosition) + gbufferPreviousModelView[3].xyz;
        float expectedZ = -prevView.z;
        float prevZ = texture(colortex11, prev.xy).r;
        if (abs(prevZ - expectedZ) < expectedZ * 0.05 + 0.05) {
            ivec2 ppx = ivec2(prev.xy * viewSize());
            vec4 a = texelFetch(colortex14, ppx, 0);
            vec4 b = texelFetch(colortex15, ppx, 0);
            float M = min(b.a, float(RESTIR_MAX_HISTORY));
            if (M > 0.0) {
                vec3 x = a.xyz + previousCameraPosition - cameraPosition;   // stored relative to last camera
                float w = restirTarget(b.rgb, x, posP, nP) * a.w * M;
                reservoirUpdate(r, x, b.rgb, w, M, restirRand(gl_FragCoord.xy, 1));
            }
        }
    }
    reservoirFinalize(r, posP, nP);
    outResA = vec4(r.pos, r.W);
    outResB = vec4(r.L, r.M);
    outGI = vec4(s.L, s.ao);       // raw sample; deferred1 replaces rgb with the resampled estimate
#else
    vec3 sum = vec3(0.0);
    float ao = 0.0;
    for (int ray = 0; ray < GI_RAYS; ray++) {
        // Two decorrelated animated noise values per ray; TAA-friendly low-discrepancy pattern.
        vec2 u = vec2(ignT(gl_FragCoord.xy + float(ray) * 31.0), ignT(gl_FragCoord.yx + 17.0 + float(ray) * 13.0));
        vec3 dir = cosineHemisphere(n, u);
        if (dot(dir, geoN) < 0.0) dir = reflect(dir, geoN);   // normal maps can point under the surface
        GISample s = traceScreenGI(viewPos, origin, dir, skyVis, ignT(gl_FragCoord.xy + 7.0 + float(ray) * 5.0));
        sum += clampRadiance(s.L);
        ao  += s.ao;
    }
    outGI = vec4(sum / float(GI_RAYS), ao / float(GI_RAYS));
#endif
}
#endif
