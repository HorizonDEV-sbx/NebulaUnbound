// =====================================================================================
//  composite2: bilateral upsample of quarter-res clouds/fog and compositing, underwater
//  absorption, border fog into the sky, blindness/darkness.
// =====================================================================================
#include "/lib/header.glsl"
#include "/lib/atmosphere.glsl"
#include "/lib/water.glsl"
#include "/lib/raytrace.glsl"

#ifdef VSH
out vec2 uv;
flat out vec3 sunDir, sunE, moonE;
void main() {
    gl_Position = ftransform(); uv = gl_MultiTexCoord0.xy;
    sunDir = normalize(mat3(gbufferModelViewInverse) * sunPosition);
    sunE = fetchSunColor(); moonE = fetchMoonColor();
}
#else
in vec2 uv;
flat in vec3 sunDir, sunE, moonE;

// Clouds stop marching at T = 0.02 and are upsampled from quarter res, so their edge
// transmittance is never exactly 0. The sun and moon are thousands of times brighter than
// the cloud, so they must vanish well before T reaches 0, or they shine straight through.
float celestialOcclusion(float T) { return T * smoothstep(0.08, 0.7, T); }

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

float viewDepthAt(vec2 tuv) {
    vec3 vp; bool dh;
    return getFullView(tuv, vp, dh) ? -vp.z : 1e6;
}

// Depth-aware upsample: weight the 4 nearest low-res samples by depth similarity.
void upsample(vec2 fragCoord, float z, out vec4 clouds, out vec4 fog) {
    vec2 lowPos = fragCoord * 0.5 - 0.5;
    vec2 base = floor(lowPos), f = fract(lowPos);
    clouds = vec4(0.0); fog = vec4(0.0);
    float wsum = 0.0;
    vec2 lowMax = floor(viewSize() * 0.5) - 1.0;
    for (int i = 0; i < 4; i++) {
        vec2 o = vec2(i & 1, i >> 1);
        vec2 lp = clamp(base + o, vec2(0.0), lowMax);
        float zl = viewDepthAt((lp * 2.0 + 1.0) / viewSize());
        float bil = (o.x > 0.5 ? f.x : 1.0 - f.x) * (o.y > 0.5 ? f.y : 1.0 - f.y);
        float w = bil * exp(-abs(zl - z) / (min(z, zl) * 0.08 + 0.1)) + 1e-4;
        clouds += texelFetch(colortex8, ivec2(lp), 0) * w;
        fog    += texelFetch(colortex13, ivec2(lp), 0) * w;
        wsum += w;
    }
    clouds /= wsum; fog /= wsum;
}

void main() {
    vec3 color = texelFetch(colortex0, ivec2(gl_FragCoord.xy), 0).rgb;
    vec3 viewPos; bool isDH;
    bool hit = getFullView(uv, viewPos, isDH);
    float z = hit ? -viewPos.z : 1e6;
    float dist = hit ? length(viewPos) : 1e6;
    bool hand = texelFetch(depthtex0, ivec2(gl_FragCoord.xy), 0).r < MC_HAND_DEPTH;

    vec4 clouds, fog;
    upsample(gl_FragCoord.xy, z, clouds, fog);
    if (hand) { clouds = vec4(0.0, 0.0, 0.0, 1.0); fog.rgb *= 0.0; fog.a = 1.0; }

#if DEBUG_VIEW == 6
    outColor = vec4(clouds.rgb, 1.0); return;
#endif
    // Opaque depth, so the sun is still seen through glass and water surfaces.
    bool openSky = texelFetch(depthtex1, ivec2(gl_FragCoord.xy), 0).r >= 1.0;
#ifdef DISTANT_HORIZONS
    openSky = openSky && texelFetch(dhDepthTex0, ivec2(gl_FragCoord.xy), 0).r >= 1.0;
#endif
    if (openSky) {
        vec3 rdSky = mat3(gbufferModelViewInverse) * normalize(screenToView(vec3(unjitter(uv), 1.0)));
#ifdef DIM_END
        color += spaceCelestial(rdSky);
#else
        color += skyCelestial(rdSky, sunDir, -sunDir, sunE, moonE) * celestialOcclusion(clouds.a) / max(clouds.a, 1e-4);
  #ifdef AURORA
        // The aurora is far above the clouds: hidden by them like the stars, but it glows
        // softly through thin cloud (no steep occlusion, it is not a point source).
        color += skyAurora(rdSky, sunDir, ignT(gl_FragCoord.xy), AURORA_STEPS);
  #endif
#endif
    }
    color = color * clouds.a + clouds.rgb;

    // Border fog: fade terrain into the atmosphere at the end of the render distance.
#ifdef BORDER_FOG
    if (hit && isEyeInWater == 0) {
  #ifdef DISTANT_HORIZONS
        float end = float(dhRenderDistance);
  #else
        float end = far;
  #endif
        float b = smoothstep(end * 0.7, end, dist);
        vec3 rd = mat3(gbufferModelViewInverse) * normalize(viewPos);
        color = mix(color, sampleSky(rd), b);
    }
#endif

    if (isEyeInWater == 1) {
        color *= exp(-(waterAbsorption() + WATER_SIGMA_S) * min(dist, 96.0));
        color += fog.rgb;
    } else if (isEyeInWater == 2) {         // lava
        color = mix(color, vec3(4.0, 0.9, 0.1), 1.0 - exp(-dist * 0.8));
    } else if (isEyeInWater == 3) {         // powder snow
        color = mix(color, vec3(0.6, 0.7, 0.8), 1.0 - exp(-dist * 0.6));
    } else {
        color = color * fog.a + fog.rgb;
    }

    float dark = max(blindness, darknessFactor);
    color *= mix(1.0, exp(-dist * 0.25), dark);
    outColor = vec4(color, 1.0);
}
#endif
