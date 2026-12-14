// =====================================================================================
//  deferred1: ReSTIR GI spatial reuse (voxel path tracing only).
//  Each pixel merges its temporal reservoir (written by `deferred`) with a few neighbours
//  on the same surface (depth + normal tests), then turns the chosen sample into the
//  diffuse GI estimate L * cos * W / π. Output goes to colortex10 like the 1 spp tracer,
//  so temporal accumulation and the à-trous denoiser work unchanged afterwards.
//
//  Neighbour samples are reconnected to this pixel without a visibility ray (cheap, slightly
//  biased towards light leaking at contact corners; the depth/normal tests keep it small).
//  A distance-ratio Jacobian accounts for the different solid angle seen from here.
// =====================================================================================
#include "/lib/header.glsl"
#include "/lib/raytrace.glsl"
#include "/lib/restir.glsl"

#ifdef VSH
out vec2 uv;
flat out float radianceCap;
void main() {
    gl_Position = ftransform();
    uv = gl_MultiTexCoord0.xy;
    float e = texelFetch(colortex9, EXPOSURE_TEXEL, 0).r;
    radianceCap = 2.0 / max(e, 1e-3);
}
#else
in vec2 uv;
flat in float radianceCap;

/* RENDERTARGETS: 10 */
layout(location = 0) out vec4 outGI;

void main() {
    ivec2 px = ivec2(gl_FragCoord.xy);
    vec4 raw = texelFetch(colortex10, px, 0);
    vec3 viewPos; bool isDH;
    bool hasSurface = getOpaqueView(uv, viewPos, isDH);
    float depth = texelFetch(depthtex1, px, 0).r;
    if (!hasSurface || isDH || depth < MC_HAND_DEPTH) { outGI = raw; return; }

    vec3 posP = viewToPlayer(viewPos);
    vec3 nV = decodeNormal(texelFetch(colortex2, px, 0).rg);
    vec3 nP = mat3(gbufferModelViewInverse) * nV;
    float linZ = -viewPos.z;

    // Own (temporal) reservoir.
    Reservoir r = reservoirInit();
    vec4 a = texelFetch(colortex14, px, 0);
    vec4 b = texelFetch(colortex15, px, 0);
    if (b.a > 0.0) reservoirUpdate(r, a.xyz, b.rgb, restirTarget(b.rgb, a.xyz, posP, nP) * a.w * b.a, b.a, 0.5);

#if RESTIR_SPATIAL_SAMPLES > 0
    float phi = restirRand(gl_FragCoord.xy, 11) * TAU;
    vec2 res = viewSize();
    for (int k = 0; k < RESTIR_SPATIAL_SAMPLES; k++) {
        vec2 off = vogelDisk(k, RESTIR_SPATIAL_SAMPLES, phi) * RESTIR_SPATIAL_RADIUS;
        ivec2 q = px + ivec2(round(off));
        if (q == px || any(lessThan(q, ivec2(0))) || any(greaterThanEqual(q, ivec2(res)))) continue;

        float dq = texelFetch(depthtex1, q, 0).r;
        if (dq >= 1.0 || dq < MC_HAND_DEPTH) continue;
        vec3 viewQ = screenToView(vec3(unjitter((vec2(q) + 0.5) / res), dq));
        if (abs(-viewQ.z - linZ) > linZ * 0.08) continue;
        vec3 nQ = decodeNormal(texelFetch(colortex2, q, 0).rg);
        if (dot(nQ, nV) < 0.9) continue;

        vec4 qa = texelFetch(colortex14, q, 0);
        vec4 qb = texelFetch(colortex15, q, 0);
        if (qb.a <= 0.0) continue;
        vec3 posQ = viewToPlayer(viewQ);
        // Solid-angle change when the sample point is seen from here instead of from q.
        float dQ = length(qa.xyz - posQ), dP = length(qa.xyz - posP);
        float J = clamp((dQ * dQ) / max(dP * dP, 1e-4), 0.2, 5.0);
        float w = restirTarget(qb.rgb, qa.xyz, posP, nP) * qa.w * qb.a * J;
        reservoirUpdate(r, qa.xyz, qb.rgb, w, qb.a, restirRand(gl_FragCoord.xy, 20 + k));
    }
#endif
    reservoirFinalize(r, posP, nP);

    vec3 d = r.pos - posP;
    float cosS = max(dot(nP, d / max(length(d), 1e-4)), 0.0);
    vec3 gi = r.L * cosS * r.W / PI;
    gi *= min(1.0, radianceCap / max(maxOf(gi), 1e-6));   // hue-preserving firefly clamp
    if (any(isnan(gi)) || any(isinf(gi))) gi = raw.rgb;
    outGI = vec4(gi, raw.a);
}
#endif
