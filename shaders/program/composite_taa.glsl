// =====================================================================================
//  composite3: Temporal anti-aliasing.
//   * reprojection from the closest depth in a 3x3 (keeps edges of foreground objects)
//   * 9-tap Catmull-Rom history fetch (sharp, no blur accumulation)
//   * YCoCg variance clipping against the current 3x3 neighborhood
//   * history weight lowered with motion to limit ghosting
// =====================================================================================
#include "/lib/header.glsl"
#include "/lib/raytrace.glsl"

#ifdef VSH
out vec2 uv;
void main() { gl_Position = ftransform(); uv = gl_MultiTexCoord0.xy; }
#else
in vec2 uv;

/* RENDERTARGETS: 0,5 */
layout(location = 0) out vec4 outColor;
layout(location = 1) out vec4 outHistory;

vec3 toYCoCg(vec3 c) { return vec3(dot(c, vec3(0.25, 0.5, 0.25)), dot(c, vec3(0.5, 0.0, -0.5)), dot(c, vec3(-0.25, 0.5, -0.25))); }
vec3 fromYCoCg(vec3 c) { return vec3(c.x + c.y - c.z, c.x + c.z, c.x - c.y - c.z); }

// Tonemapped-space weighting reduces flicker from very bright samples.
vec3 tmap(vec3 c) { return c / (1.0 + luminance(c)); }
vec3 itmap(vec3 c) { return c / max(1.0 - luminance(c), 1e-4); }

vec3 sampleHistoryCatmullRom(vec2 p) {
    vec2 res = viewSize();
    vec2 sp = p * res;
    vec2 tc = floor(sp - 0.5) + 0.5;
    vec2 f = sp - tc;
    vec2 w0 = f * (-0.5 + f * (1.0 - 0.5 * f));
    vec2 w1 = 1.0 + f * f * (-2.5 + 1.5 * f);
    vec2 w2 = f * (0.5 + f * (2.0 - 1.5 * f));
    vec2 w3 = f * f * (-0.5 + 0.5 * f);
    vec2 w12 = w1 + w2;
    vec2 tc0 = (tc - 1.0) / res, tc3 = (tc + 2.0) / res, tc12 = (tc + w2 / w12) / res;
    vec3 c = vec3(0.0);
    c += textureLod(colortex5, vec2(tc12.x, tc0.y), 0.0).rgb * w12.x * w0.y;
    c += textureLod(colortex5, vec2(tc0.x, tc12.y), 0.0).rgb * w0.x * w12.y;
    c += textureLod(colortex5, vec2(tc12.x, tc12.y), 0.0).rgb * w12.x * w12.y;
    c += textureLod(colortex5, vec2(tc3.x, tc12.y), 0.0).rgb * w3.x * w12.y;
    c += textureLod(colortex5, vec2(tc12.x, tc3.y), 0.0).rgb * w12.x * w3.y;
    float wsum = w12.x * w0.y + w0.x * w12.y + w12.x * w12.y + w3.x * w12.y + w12.x * w3.y;
    return max(c / wsum, 0.0);
}

void main() {
    ivec2 px = ivec2(gl_FragCoord.xy);
    vec3 cur = texelFetch(colortex0, px, 0).rgb;
#ifndef TAA_ENABLED
    outColor = vec4(cur, 1.0); outHistory = vec4(cur, 1.0); return;
#else
    // Neighborhood statistics + closest depth.
    vec3 m1 = vec3(0.0), m2 = vec3(0.0);
    float closest = 1.0; ivec2 closestPx = px;
    for (int y = -1; y <= 1; y++)
    for (int x = -1; x <= 1; x++) {
        ivec2 q = clamp(px + ivec2(x, y), ivec2(0), ivec2(viewSize()) - 1);
        vec3 c = toYCoCg(tmap(texelFetch(colortex0, q, 0).rgb));
        m1 += c; m2 += c * c;
        float d = texelFetch(depthtex0, q, 0).r;
        if (d < closest) { closest = d; closestPx = q; }
    }
    m1 /= 9.0; m2 /= 9.0;
    vec3 sigma = sqrt(max(m2 - m1 * m1, 0.0));

    bool hand = closest < MC_HAND_DEPTH;
    vec3 vp; bool dh;
    getFullView((vec2(closestPx) + 0.5) / viewSize(), vp, dh);
    vec3 prev = reprojectPlayer(viewToPlayer(vp));
    vec2 prevUV = hand ? uv : prev.xy + (uv - (vec2(closestPx) + 0.5) / viewSize());

    float w = 0.9;
    if (any(lessThan(prevUV, vec2(0.0))) || any(greaterThan(prevUV, vec2(1.0)))) w = 0.0;
    vec2 velPx = (uv - prevUV) * viewSize();
    w *= mix(1.0, 0.75, saturate(length(velPx) / 16.0));
    if (hand) w = 0.6;

    vec3 hist = toYCoCg(tmap(sampleHistoryCatmullRom(prevUV)));
    // Variance clip: clip toward the mean instead of clamping per-channel (less color shift).
    vec3 boxMin = m1 - sigma * 1.25, boxMax = m1 + sigma * 1.25;
    vec3 center = 0.5 * (boxMax + boxMin), ext = 0.5 * (boxMax - boxMin) + 1e-5;
    vec3 off = hist - center;
    vec3 ts = abs(off / ext);
    float t = max(ts.x, max(ts.y, ts.z));
    if (t > 1.0) hist = center + off / t;

    vec3 res = mix(toYCoCg(tmap(cur)), hist, w);
    vec3 outc = itmap(fromYCoCg(res));
    if (any(isnan(outc))) outc = cur;
    outColor = vec4(outc, 1.0);
    outHistory = vec4(outc, 1.0);
#endif
}
#endif
