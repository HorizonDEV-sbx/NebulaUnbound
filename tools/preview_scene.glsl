// Preview-only pass: what deferred4 + composite produce for sky pixels (sky LUT + sun/moon/stars).
// Rendered by tools/preview.c between the real `prepare` and `final` programs.
#include "/lib/header.glsl"
#include "/lib/atmosphere.glsl"

#ifdef VSH
out vec2 uv;
void main() { gl_Position = ftransform(); uv = gl_MultiTexCoord0.xy; }
#else
in vec2 uv;
layout(location = 0) out vec4 outColor;
void main() {
    vec3 viewPos = screenToView(vec3(uv, 1.0));
    vec3 rd = normalize(mat3(gbufferModelViewInverse) * viewPos);
    vec3 sunDir = normalize(mat3(gbufferModelViewInverse) * sunPosition);
    vec3 c = sampleSky(rd) + skyCelestial(rd, sunDir, -sunDir, fetchSunColor(), fetchMoonColor());
    outColor = vec4(c, 1.0);
}
#endif
