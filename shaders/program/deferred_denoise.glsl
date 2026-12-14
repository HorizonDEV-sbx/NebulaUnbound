// =====================================================================================
//  deferred3 / deferred4: edge-aware à-trous wavelet filter on GI irradiance.
//  5x5 B3-spline kernel, dilated by STEP. Weights stop at depth discontinuities (relative
//  plane distance) and normal creases. Young history (few accumulated frames) gets a wider
//  effective kernel; converged history is barely touched, preserving contact detail.
// =====================================================================================
#include "/lib/header.glsl"
#include "/lib/raytrace.glsl"

#ifdef VSH
out vec2 uv;
void main() { gl_Position = ftransform(); uv = gl_MultiTexCoord0.xy; }
#else
in vec2 uv;

/* RENDERTARGETS: 10 */
layout(location = 0) out vec4 outGI;

#ifdef DENOISE_FIRST
  #define SRC colortex6
  #define STEP 1
#else
  #define SRC colortex10
  #define STEP 3
#endif

void main() {
    ivec2 px = ivec2(gl_FragCoord.xy);
    vec4 center = texelFetch(SRC, px, 0);
    vec3 viewPos; bool isDH;
    if (!getOpaqueView(uv, viewPos, isDH) || isDH) { outGI = center; return; }

    vec3 n = decodeNormal(texelFetch(colortex2, px, 0).rg);
    float z = -viewPos.z;
    float historyLen = center.a;
    float strength = saturate(1.0 - historyLen / float(GI_HISTORY)) * 0.8 + 0.2;

    const float k[3] = float[3](0.375, 0.25, 0.0625);
    vec3 sum = center.rgb * k[0] * k[0];
    float wsum = k[0] * k[0];
    for (int y = -2; y <= 2; y++)
    for (int x = -2; x <= 2; x++) {
        if (x == 0 && y == 0) continue;
        ivec2 q = px + ivec2(x, y) * STEP;
        if (any(lessThan(q, ivec2(0))) || any(greaterThanEqual(q, ivec2(viewSize())))) continue;
        float dq = texelFetch(depthtex1, q, 0).r;
        if (dq >= 1.0) continue;
        float zq = linearizeDepthExact(dq);
        vec3 nq = decodeNormal(texelFetch(colortex2, q, 0).rg);
        float wz = exp(-abs(zq - z) / (z * 0.03 * float(STEP) + 0.02));
        float wn = pow(max(dot(n, nq), 0.0), 16.0);
        float w = k[abs(x)] * k[abs(y)] * wz * wn * strength;
        sum += texelFetch(SRC, q, 0).rgb * w;
        wsum += w;
    }
    outGI = vec4(sum / wsum, historyLen);
}
#endif
