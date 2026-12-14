// =====================================================================================
//  deferred2: GI temporal accumulation.
//  Reproject each pixel into last frame, validate with linear depth (colortex11), and blend
//  with an exponential moving average whose weight is 1/historyLength. Disocclusions reset
//  history to 1 so they converge from scratch instead of ghosting.
// =====================================================================================
#include "/lib/header.glsl"
#include "/lib/raytrace.glsl"

#ifdef VSH
out vec2 uv;
void main() { gl_Position = ftransform(); uv = gl_MultiTexCoord0.xy; }
#else
in vec2 uv;

/* RENDERTARGETS: 6,11 */
layout(location = 0) out vec4 outHistory;
layout(location = 1) out vec4 outDepth;

void main() {
    ivec2 px = ivec2(gl_FragCoord.xy);
    vec4 cur = texelFetch(colortex10, px, 0);
    vec3 viewPos; bool isDH;
    if (!getOpaqueView(uv, viewPos, isDH)) { outHistory = vec4(0.0); outDepth = vec4(0.0); return; }

    float linZ = -viewPos.z;
    vec3 playerPos = viewToPlayer(viewPos);
    vec3 prev = reprojectPlayer(playerPos);

    // Expected linear depth in the previous frame for this point.
    vec3 prevView = mat3(gbufferPreviousModelView) * (playerPos + cameraPosition - previousCameraPosition) + gbufferPreviousModelView[3].xyz;
    float expectedZ = -prevView.z;

    float len = 1.0;
    vec3 hist = cur.rgb;
    if (all(greaterThan(prev.xy, vec2(0.0))) && all(lessThan(prev.xy, vec2(1.0)))) {
        float prevZ = texture(colortex11, prev.xy).r;
        if (abs(prevZ - expectedZ) < expectedZ * 0.05 + 0.05) {
            vec4 h = texture(colortex6, prev.xy);
            len = min(h.a + 1.0, float(GI_HISTORY));
            hist = h.rgb;
        }
    }
    outHistory = vec4(mix(hist, cur.rgb, 1.0 / len), len);
    outDepth = vec4(linZ, 0.0, 0.0, 1.0);
}
#endif
