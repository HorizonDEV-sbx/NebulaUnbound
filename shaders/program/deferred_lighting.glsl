// =====================================================================================
//  deferred5: deferred lighting of all opaque geometry + sky.
//    direct sun/moon  : GGX + Lambert, PCSS shadows, colored shadows, contact shadows
//    subsurface       : shadow-map thickness transmission (foliage, LabPBR SSS)
//    indirect diffuse : denoised SSGI irradiance (or sky-occluded ambient when GI is off)
//    indirect specular: sky for rough surfaces (smooth ones get SSR in composite)
//    block light      : blackbody-tinted lightmap with physical-ish inverse-square falloff
//    emissive         : LabPBR emission + auto-emission + additive overlays from colortex0
// =====================================================================================
#include "/lib/header.glsl"
#include "/lib/atmosphere.glsl"
#include "/lib/brdf.glsl"
#include "/lib/shadows.glsl"
#include "/lib/raytrace.glsl"
#ifdef COLORED_BLOCKLIGHT
#include "/lib/voxel.glsl"
#include "/lib/floodfill.glsl"
#endif

#ifdef VSH
out vec2 uv;
// All per-frame constants resolved here: 4 vertices instead of ~2 million fragments.
flat out vec3 sunDir, moonDir, lightDirView;
flat out vec3 sunE, moonE, lightE, skyAmbient, blockColor;
flat out float emissionScale;
void main() {
    gl_Position = ftransform();
    uv = gl_MultiTexCoord0.xy;
    sunDir  = normalize(mat3(gbufferModelViewInverse) * sunPosition);
    moonDir = -sunDir;
    lightDirView = normalize(shadowLightPosition);
    sunE  = fetchSunColor();
    moonE = fetchMoonColor();
    lightE = sunAngle < 0.5 ? sunE : moonE;
    skyAmbient = fetchSkyAmbient();
    blockColor = blackbody(float(BLOCKLIGHT_TEMPERATURE)) * BLOCKLIGHT_STRENGTH;
    float exposure = texelFetch(colortex9, EXPOSURE_TEXEL, 0).r;
    emissionScale = min(1.0, 0.6 / max(exposure, 1e-3));
}
#else
in vec2 uv;
flat in vec3 sunDir, moonDir, lightDirView;
flat in vec3 sunE, moonE, lightE, skyAmbient, blockColor;
flat in float emissionScale;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

#if defined GI_ENABLED && defined GI_DENOISE
  #define GI_TEX colortex10
#else
  #define GI_TEX colortex6
#endif

// Block light falloff. The lightmap encodes Manhattan distance to the source (level 15 - d).
// Blend a physical inverse-square term (sharp, realistic near lamps) with a soft tail.
float blockFalloff(float lm) {
    float d = (1.0 - lm) * 15.0;
    return (1.0 / (1.0 + d * d * 0.35)) * smoothstep(0.0, 0.1, lm) * 0.75 + pow(lm, 4.0) * 0.25;
}

// Short screen-space march toward the light: catches contact shadows the shadow map misses.
float contactShadow(vec3 viewPos, vec3 l, float dither) {
    float len = 0.25 + 0.004 * -viewPos.z;
    vec3 stepV = l * len / float(CONTACT_SHADOW_STEPS);
    vec3 p = viewPos + stepV * dither;
    for (int i = 0; i < CONTACT_SHADOW_STEPS; i++, p += stepV) {
        vec3 s = viewToScreen(p);
        if (any(lessThan(s.xy, vec2(0.0))) || any(greaterThan(s.xy, vec2(1.0)))) break;
        float d = texture(depthtex1, s.xy).r;
        if (d < MC_HAND_DEPTH) continue;
        float dz = -p.z - linearizeDepthExact(d);
        if (dz > 0.02 && dz < 0.25) return 0.0;
    }
    return 1.0;
}

void main() {
    ivec2 px = ivec2(gl_FragCoord.xy);
    vec3 overlay = texelFetch(colortex0, px, 0).rgb;   // eyes, glint etc. drawn before us
    vec3 viewPos; bool isDH;
    bool hasSurface = getOpaqueView(uv, viewPos, isDH);
    vec3 viewDir = normalize(viewPos);
    vec3 playerDir = mat3(gbufferModelViewInverse) * viewDir;

    if (!hasSurface) {
        // Sun/moon/stars are added in composite2, behind the clouds (see composite_apply).
        vec3 sky = sampleSky(playerDir);
        outColor = vec4(sky + overlay, 1.0);
        return;
    }

    float depth = texelFetch(depthtex1, px, 0).r;
    bool isHand = depth < MC_HAND_DEPTH && !isDH;
    vec4 albedoRaw = texelFetch(colortex1, px, 0);
    vec4 nlm  = texelFetch(colortex2, px, 0);
    vec4 spec = texelFetch(colortex3, px, 0);
    vec4 geo  = texelFetch(colortex12, px, 0);
    int id = int(albedoRaw.a * 255.0 + 0.5);
    Material m = decodeMaterial(srgbToLinear(albedoRaw.rgb), spec, id);
    vec3 n = decodeNormal(nlm.rg);
    vec3 geoN = decodeNormal(geo.rg);
    vec2 lm = nlm.ba;
    float ao = geo.b;
    vec3 playerPos = viewToPlayer(viewPos);
    vec3 geoNPlayer = mat3(gbufferModelViewInverse) * geoN;
    float dither = ignT(gl_FragCoord.xy);
    vec3 v = -viewDir;

    // ------------------------------------------------------------ Direct light + shadows
    float NdotLgeo = dot(geoN, lightDirView);
    bool wantSSS = m.sss > 0.0 && SSS_STRENGTH > 0.0;
    vec3 shadow = vec3(0.0);
    float thickness = 0.0;
    float dist = length(playerPos);
    float lmShadow = smoothstep(0.82, 0.95, lm.y);              // fallback beyond shadow range
    if ((NdotLgeo > 0.0 || wantSSS) && !isDH) {
        float fade = smoothstep(shadowDistance * 0.8, shadowDistance * 0.98, dist);
        if (fade < 1.0) {
            ShadowResult s = computeShadow(isHand ? vec3(0.0, -0.2, 0.0) : playerPos, geoNPlayer, saturate(NdotLgeo), dither, wantSSS);
            shadow = mix(s.light, vec3(lmShadow), fade);
            thickness = mix(s.thickness, 1.0 - lmShadow, fade);
        } else { shadow = vec3(lmShadow); thickness = 1.0 - lmShadow; }
    } else if (isDH) {
        shadow = vec3(lmShadow * step(0.0, NdotLgeo));
        thickness = 1.0 - lmShadow;
    }
#ifdef CONTACT_SHADOWS
    if (NdotLgeo > 0.0 && !isHand && !isDH && maxOf(shadow) > 0.0 && dist < 48.0)
        shadow *= contactShadow(viewPos + geoN * 0.01, lightDirView, dither);
#endif

    vec3 specDirect;
    vec3 diffDirect = directBRDF(n, v, lightDirView, m, specDirect);
    if (NdotLgeo <= 0.0) { diffDirect = vec3(0.0); specDirect = vec3(0.0); }
    vec3 color = (diffDirect + specDirect) * lightE * shadow;

    // ------------------------------------------------------------ Subsurface scattering
    if (wantSSS) {
        // Light entering the back face travels `thickness` blocks inside the material.
        float sigma = 6.0 / max(m.sss, 0.05);
        float trans = exp(-thickness * sigma);
        float mu = dot(viewDir, lightDirView);
        float phase = mix(phaseHG(mu, 0.55), 0.0795775, 0.4) * PI;
        float back = saturate(-dot(n, lightDirView)) * 0.6 + 0.4;
        color += m.albedo * m.albedo * lightE * trans * phase * back * m.sss * SSS_STRENGTH * lmShadow;
    }

    // ------------------------------------------------------------ Indirect diffuse
    float NdotV = max(dot(n, v), 1e-4);
    vec3 Fr = fresnelSchlickRough(NdotV, m.f0, m.roughness);
    vec3 kd = m.metal ? vec3(0.0) : (1.0 - Fr);
#ifdef GI_ENABLED
    vec3 irr = isDH || isHand ? skyAmbient * sqr(lm.y) : texelFetch(GI_TEX, px, 0).rgb;
    irr *= GI_STRENGTH;
#else
    vec3 irr = skyAmbient * sqr(lm.y);
#endif
    color += m.albedo * kd * irr * ao;

    // ------------------------------------------------------------ Block light + hand light
    float handI = 0.0;
    if (heldBlockLightValue > 0 || heldBlockLightValue2 > 0) {
        float hl = float(max(heldBlockLightValue, heldBlockLightValue2)) / 15.0;
        handI = hl * 2.0 / (1.0 + dist * dist * 0.18) * (0.3 + 0.7 * saturate(dot(n, v)));
    }
#ifdef COLORED_BLOCKLIGHT
    // Intensity from the vanilla lightmap (exact occlusion), colour from the light volume.
    vec3 blockTint = isDH ? blockColor : floodTint(playerPos + geoNPlayer * 0.5, blockColor);
#else
    vec3 blockTint = blockColor;
#endif
    color += m.albedo * kd * (blockTint * blockFalloff(lm.x) * ao + blockColor * handI);

    // ------------------------------------------------------------ Indirect specular (rough part)
#ifdef SSR_ENABLED
    float ssrWeight = smoothstep(0.30, 0.40, m.smoothness) * float(!isDH && !isHand);
#else
    float ssrWeight = 0.0;
#endif
    vec3 r = reflect(viewDir, n);
    vec3 rPlayer = mat3(gbufferModelViewInverse) * r;
    vec3 env = mix(skyAmbient, sampleSky(rPlayer), saturate(m.smoothness * 1.5)) * pow(lm.y, 3.0);
    color += env * envBRDFApprox(m.f0, NdotV, m.roughness) * ao * (1.0 - ssrWeight);

    // ------------------------------------------------------------ Emission + ambient floor
    vec3 emissive = m.albedo * m.emission * EMISSION_STRENGTH;
    if (id == MAT_LAVA) emissive *= 2.0;
    emissive *= emissionScale;
    color += emissive;
    color += m.albedo * (MIN_LIGHT + nightVision * 0.15) * ao;
    color += overlay;

#if DEBUG_VIEW == 1
    color = m.albedo;
#elif DEBUG_VIEW == 2
    color = n * 0.5 + 0.5;
#elif DEBUG_VIEW == 3
    color = irr;
#elif DEBUG_VIEW == 4
    color = shadow;
#elif DEBUG_VIEW == 5
    color = vec3(m.smoothness, m.f0.g, m.sss);
#endif
    outColor = vec4(max(color, 0.0), 1.0);
}
#endif
