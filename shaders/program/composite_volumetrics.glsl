// =====================================================================================
//  composite1: QUARTER-RESOLUTION volumetrics.
//  Only fragments in the bottom-left quadrant do work; each represents a 2x2 block of the
//  full-res image. The other 3/4 of fragments exit immediately (≈ free). composite2 then
//  upsamples bilaterally. Clouds and fog are low-frequency, and TAA cleans the dither.
// =====================================================================================
#include "/lib/header.glsl"
#include "/lib/noise.glsl"
#include "/lib/atmosphere.glsl"
#include "/lib/shadows.glsl"
#include "/lib/water.glsl"
#include "/lib/clouds.glsl"
#include "/lib/fog.glsl"
#include "/lib/raytrace.glsl"

#ifdef VSH
flat out vec3 lightDirPlayer, lightE, skyAmbient;
flat out float skyExposure;
void main() {
    gl_Position = ftransform();
    lightDirPlayer = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
    lightE = sunAngle < 0.5 ? fetchSunColor() : fetchMoonColor();
    skyAmbient = fetchSkyAmbient();
    // How "outdoors" the camera is: stops caves filling with bright sky-lit fog.
    skyExposure = smoothstep(0.0, 1.0, float(eyeBrightnessSmooth.y) / 240.0);
}
#else
flat in vec3 lightDirPlayer, lightE, skyAmbient;
flat in float skyExposure;

/* RENDERTARGETS: 8,13 */
layout(location = 0) out vec4 outClouds;
layout(location = 1) out vec4 outFog;

void main() {
    vec2 half_ = floor(viewSize() * 0.5);
    if (gl_FragCoord.x >= half_.x || gl_FragCoord.y >= half_.y) {
        outClouds = vec4(0.0, 0.0, 0.0, 1.0); outFog = vec4(0.0, 0.0, 0.0, 1.0); return;
    }
    vec2 uv = (floor(gl_FragCoord.xy) * 2.0 + 1.0) / viewSize();
    vec3 viewPos; bool isDH;
    bool hit = getFullView(uv, viewPos, isDH);
    vec3 rd = normalize(mat3(gbufferModelViewInverse) * viewPos);
    float dist = hit ? length(viewPos) : 1e6;
    float dither = ignT(gl_FragCoord.xy);

    outClouds = vec4(0.0, 0.0, 0.0, 1.0);
#if defined VOLUMETRIC_CLOUDS && !defined DIM_END
    if (isEyeInWater == 0)
        outClouds = renderClouds(rd, dist, lightDirPlayer, lightE, skyAmbient, dither);
#endif

    outFog = vec4(0.0, 0.0, 0.0, 1.0);
#ifdef VOLUMETRIC_FOG
    outFog = volumetricFog(rd, dist, lightDirPlayer, lightE, skyAmbient, isEyeInWater == 1 ? 1.0 : skyExposure, fract(dither + 0.5));
#endif
#if DEBUG_VIEW == 6
    outFog = vec4(0.0, 0.0, 0.0, 1.0);
#endif
}
#endif
