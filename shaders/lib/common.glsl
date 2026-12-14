// Core math, encodings, space transforms, noise. Requires uniforms.glsl.
#ifndef COMMON_GLSL
#define COMMON_GLSL

#define PI      3.14159265359
#define TAU     6.28318530718
#define HALF_PI 1.57079632679
#define saturate(x) clamp(x, 0.0, 1.0)
#define MC_HAND_DEPTH 0.56

vec2  viewSize()  { return vec2(viewWidth, viewHeight); }
vec2  texelSize() { return 1.0 / vec2(viewWidth, viewHeight); }

float sqr(float x) { return x * x; }
float pow5(float x) { float x2 = x * x; return x2 * x2 * x; }
float maxOf(vec3 v) { return max(v.x, max(v.y, v.z)); }
float luminance(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }

vec3 srgbToLinear(vec3 c) {
    return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}
vec3 linearToSrgb(vec3 c) {
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// Blackbody approximation (Tanner Helland fit), returns linear RGB normalized to max 1.
vec3 blackbody(float t) {
    t /= 100.0;
    vec3 c;
    c.r = t <= 66.0 ? 1.0 : saturate(1.29293618 * pow(t - 60.0, -0.1332047592));
    c.g = t <= 66.0 ? saturate(0.39008157 * log(t) - 0.63184144) : saturate(1.12989086 * pow(t - 60.0, -0.0755148492));
    c.b = t >= 66.0 ? 1.0 : (t <= 19.0 ? 0.0 : saturate(0.54320679 * log(t - 10.0) - 1.19625408));
    return srgbToLinear(c);
}

// ------------------------------------------------------------ Octahedral normal encoding
vec2 octWrap(vec2 v) { return (1.0 - abs(v.yx)) * vec2(v.x >= 0.0 ? 1.0 : -1.0, v.y >= 0.0 ? 1.0 : -1.0); }
vec2 encodeNormal(vec3 n) {
    n /= abs(n.x) + abs(n.y) + abs(n.z);
    n.xy = n.z >= 0.0 ? n.xy : octWrap(n.xy);
    return n.xy * 0.5 + 0.5;
}
vec3 decodeNormal(vec2 e) {
    e = e * 2.0 - 1.0;
    vec3 n = vec3(e, 1.0 - abs(e.x) - abs(e.y));
    float t = saturate(-n.z);
    n.xy += vec2(n.x >= 0.0 ? -t : t, n.y >= 0.0 ? -t : t);
    return normalize(n);
}

// ------------------------------------------------------------ Space transforms
vec3 projectAndDivide(mat4 m, vec3 p) { vec4 h = m * vec4(p, 1.0); return h.xyz / h.w; }
vec3 screenToView(vec3 s)   { return projectAndDivide(gbufferProjectionInverse, s * 2.0 - 1.0); }
vec3 viewToScreen(vec3 v)   { return projectAndDivide(gbufferProjection, v) * 0.5 + 0.5; }
vec3 viewToPlayer(vec3 v)   { return mat3(gbufferModelViewInverse) * v + gbufferModelViewInverse[3].xyz; }
vec3 playerToView(vec3 p)   { return mat3(gbufferModelView) * p + gbufferModelView[3].xyz; }
float linearizeDepth(float d) { return (near * far * 4.0) / (far * 4.0 + d * (near - far * 4.0)); }
float linearizeDepthExact(float d) { float z = d * 2.0 - 1.0; return 2.0 * near * far / (far + near - z * (far - near)); }

// Reproject a player-space position into last frame's screen space (camera motion only).
vec3 reprojectPlayer(vec3 playerPos) {
    vec3 prevPlayer = playerPos + cameraPosition - previousCameraPosition;
    vec3 prevView = mat3(gbufferPreviousModelView) * prevPlayer + gbufferPreviousModelView[3].xyz;
    return projectAndDivide(gbufferPreviousProjection, prevView) * 0.5 + 0.5;
}

// ------------------------------------------------------------ Noise
// Interleaved gradient noise, animated with the golden ratio so TAA integrates it.
float ign(vec2 p) { return fract(52.9829189 * fract(0.06711056 * p.x + 0.00583715 * p.y)); }
float ignT(vec2 p) { return fract(ign(p) + float(frameCounter % 64) * 0.618033988); }
vec2  r2(float n) { return fract(n * vec2(0.754877666, 0.569840291) + 0.5); }
float hash12(vec2 p) { vec3 p3 = fract(vec3(p.xyx) * 0.1031); p3 += dot(p3, p3.yzx + 33.33); return fract((p3.x + p3.y) * p3.z); }
vec2  hash22(vec2 p) { vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973)); p3 += dot(p3, p3.yzx + 33.33); return fract((p3.xx + p3.yz) * p3.zy); }

// Vogel (golden angle) disk: well-distributed, rotate per pixel with `phi`.
vec2 vogelDisk(int i, int n, float phi) {
    float r = sqrt((float(i) + 0.5) / float(n));
    float theta = float(i) * 2.39996323 + phi;
    return r * vec2(cos(theta), sin(theta));
}

// TAA sub-pixel jitter (Halton 2,3), in NDC units. Applied in every gbuffers vertex shader.
vec2 halton23(int i) {
    vec2 r = vec2(0.0); vec2 f = vec2(1.0); int a = i, b = i;
    for (int k = 0; k < 4; k++) { f.x *= 0.5;        r.x += f.x * float(a % 2); a /= 2; }
    for (int k = 0; k < 3; k++) { f.y /= 3.0;        r.y += f.y * float(b % 3); b /= 3; }
    return r;
}
vec2 taaJitter() {
#ifdef TAA_ENABLED
    return (halton23(frameCounter % 8 + 1) * 2.0 - 1.0) / viewSize();
#else
    return vec2(0.0);
#endif
}

// ------------------------------------------------------------ Global light colors (prepare pass, row 127 of colortex4)
// Auto exposure lives in colortex9 next to the colored-light volume (see buffers.glsl).
#define EXPOSURE_TEXEL ivec2(0, 512)

vec3 fetchSunColor()     { return texelFetch(colortex4, ivec2(0, 127), 0).rgb; }
vec3 fetchMoonColor()    { return texelFetch(colortex4, ivec2(1, 127), 0).rgb; }
vec3 fetchSkyAmbient()   { return texelFetch(colortex4, ivec2(2, 127), 0).rgb; }

#endif
