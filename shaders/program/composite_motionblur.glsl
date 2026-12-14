// composite5: camera motion blur from depth reprojection, shutter-angle scaled.
#include "/lib/header.glsl"
#include "/lib/raytrace.glsl"

#ifdef VSH
out vec2 uv;
void main() { gl_Position = ftransform(); uv = gl_MultiTexCoord0.xy; }
#else
in vec2 uv;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

void main() {
    ivec2 px = ivec2(gl_FragCoord.xy);
    vec3 color = texelFetch(colortex0, px, 0).rgb;
    float depth = texelFetch(depthtex0, px, 0).r;
    if (depth < MC_HAND_DEPTH) { outColor = vec4(color, 1.0); return; }
    vec3 vp; bool dh;
    getFullView(uv, vp, dh);
    if (depth >= 1.0 && !dh) vp = normalize(vp) * far;            // sky: rotation-only blur
    vec2 prev = reprojectPlayer(viewToPlayer(vp)).xy;
    // Normalise to a 60 fps, 180° shutter look regardless of the actual frame rate.
    vec2 vel = (uv - prev) * MOTION_BLUR_STRENGTH * (1.0 / 60.0) / max(frameTime, 1e-3) * 0.5;
    float lenPx = length(vel * viewSize());
    if (lenPx < 0.5) { outColor = vec4(color, 1.0); return; }
    vel *= min(1.0, 48.0 / lenPx);
    float dither = ign(gl_FragCoord.xy);
    vec3 sum = vec3(0.0);
    for (int i = 0; i < MOTION_BLUR_SAMPLES; i++) {
        float t = (float(i) + dither) / float(MOTION_BLUR_SAMPLES) - 0.5;
        vec2 s = uv + vel * t;
        if (textureLod(depthtex0, s, 0.0).r < MC_HAND_DEPTH) s = uv;
        sum += textureLod(colortex0, s, 0.0).rgb;
    }
    outColor = vec4(sum / float(MOTION_BLUR_SAMPLES), 1.0);
}
#endif
