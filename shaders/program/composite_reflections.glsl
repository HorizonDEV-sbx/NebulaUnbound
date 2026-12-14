// =====================================================================================
//  composite: water shading + screen-space reflections.
//   Water : refraction (normal-offset, validated), Beer-Lambert absorption by optical depth,
//           single-scatter inscatter, exact dielectric Fresnel, SSR reflection, sun glint.
//   Opaque: SSR for smoothness > 0.35 (metals, polished stone, wet ground, puddles),
//           GGX VNDF-sampled for rough reflections, resolved by TAA.
//   Glass : SSR reflection added on top of the forward-shaded glass.
// =====================================================================================
#include "/lib/header.glsl"
#include "/lib/atmosphere.glsl"
#include "/lib/brdf.glsl"
#include "/lib/shadows.glsl"
#include "/lib/raytrace.glsl"
#include "/lib/water.glsl"

#ifdef VSH
out vec2 uv;
flat out vec3 sunDir, moonDir, lightDirView;
flat out vec3 sunE, moonE, lightE, skyAmbient;
void main() {
    gl_Position = ftransform();
    uv = gl_MultiTexCoord0.xy;
    sunDir  = normalize(mat3(gbufferModelViewInverse) * sunPosition);
    moonDir = -sunDir;
    lightDirView = normalize(shadowLightPosition);
    sunE = fetchSunColor(); moonE = fetchMoonColor();
    lightE = sunAngle < 0.5 ? sunE : moonE;
    skyAmbient = fetchSkyAmbient();
}
#else
in vec2 uv;
flat in vec3 sunDir, moonDir, lightDirView;
flat in vec3 sunE, moonE, lightE, skyAmbient;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

// Reflection along view-space direction r. Falls back to sky (gated by skylight) on miss.
vec3 traceReflection(vec3 viewPos, vec3 r, float skyLm, float dither, out float hitMask) {
    hitMask = 0.0;
    vec3 hit;
#ifdef SSR_ENABLED
    if (traceScreen(viewPos, r, far, SSR_STEPS, SSR_REFINE, dither, hit)) {
        // Fade near screen edges to hide the screen-space limitation.
        vec2 edge = smoothstep(0.0, 0.08, hit.xy) * smoothstep(1.0, 0.92, hit.xy);
        hitMask = edge.x * edge.y;
    }
#endif
    vec3 rPlayer = mat3(gbufferModelViewInverse) * r;
    vec3 sky = sampleSky(rPlayer);
#if defined AURORA && !defined DIM_END
    sky += skyAurora(rPlayer, normalize(mat3(gbufferModelViewInverse) * sunPosition), ignT(gl_FragCoord.xy), AURORA_STEPS / 2);
#endif
    // The sun disc itself is added analytically by the caller's GGX term, not here.
    sky *= sqr(skyLm) * skyLm;
    vec3 scene = hitMask > 0.0 ? textureLod(colortex0, hit.xy, 0.0).rgb : vec3(0.0);
    return mix(sky, scene, hitMask);
}

void main() {
    ivec2 px = ivec2(gl_FragCoord.xy);
    vec3 color = texelFetch(colortex0, px, 0).rgb;
    vec4 surf = texelFetch(colortex7, px, 0);
    int mask = int(surf.b * 255.0 + 0.5);
    float dither = ignT(gl_FragCoord.xy);

    // ================================================================ WATER
    if (mask == MAT_WATER) {
        vec3 vp0; bool dh0;
        getFullView(uv, vp0, dh0);
        vec3 n = decodeNormal(surf.rg);
        vec3 viewDir = normalize(vp0);
        float skyLm = surf.a;

        if (isEyeInWater == 0) {
            // ---- Refraction: offset by the wave normal, scaled down with distance.
            vec3 nFlat = mat3(gbufferModelView) * vec3(0.0, 1.0, 0.0);
            vec2 offset = (n - nFlat).xy * WATER_REFRACTION * 0.6 / max(-vp0.z, 1.0);
            vec2 ruv = uv + offset;
            vec3 vp1; bool dh1;
            bool floorHit = getOpaqueView(ruv, vp1, dh1);
            if (floorHit && vp1.z > vp0.z) {                // refracted sample is in front of water -> invalid
                ruv = uv; floorHit = getOpaqueView(ruv, vp1, dh1);
            }
            vec3 floorColor = textureLod(colortex0, ruv, 0.0).rgb;
            float waterDist = floorHit ? distance(vp0, vp1) : 64.0;

            // ---- Beer-Lambert absorption + single scattering in the water column
            vec3 sigmaA = waterAbsorption();
            vec3 sigmaE = sigmaA + WATER_SIGMA_S;
            vec3 T = exp(-sigmaE * waterDist);
            vec3 inLight = lightE * 0.0795775 * smoothstep(0.85, 0.95, skyLm) + skyAmbient * sqr(skyLm);
            vec3 inscatter = inLight * WATER_SIGMA_S / sigmaE * (1.0 - T);
            vec3 refracted = floorColor * T + inscatter;

            // ---- Reflection + Fresnel
            vec3 r = reflect(viewDir, n);
            float hitMask;
            vec3 refl = traceReflection(vp0, r, skyLm, dither, hitMask);
            float F = fresnelDielectric(saturate(dot(-viewDir, n)), 1.0 / 1.333);
            color = mix(refracted, refl, F);

            // ---- Sun glint (GGX, very smooth)
            vec3 playerPos = viewToPlayer(vp0);
            vec3 sh = shadowSimple(playerPos + vec3(0.0, 0.05, 0.0));
            Material wm = decodeMaterial(vec3(0.0), vec4(0.985, 0.02, 0.0, 0.0), MAT_WATER);
            vec3 specL; directBRDF(n, -viewDir, lightDirView, wm, specL);
            color += specL * lightE * sh;
        } else {
            // Looking up at the surface from below: Snell's window + total internal reflection.
            float F = fresnelDielectric(saturate(dot(-viewDir, -n)), 1.333);
            vec3 below = skyAmbient * sqr(skyLm) * WATER_SIGMA_S / (waterAbsorption() + WATER_SIGMA_S);
            color = mix(color, below, F);
        }
    }
    // ================================================================ GLASS
    else if (mask == MAT_GLASS) {
        vec3 vp0; bool dh0;
        getFullView(uv, vp0, dh0);
        vec3 n = decodeNormal(surf.rg);
        vec3 viewDir = normalize(vp0);
        float hitMask;
        vec3 refl = traceReflection(vp0, reflect(viewDir, n), surf.a, dither, hitMask);
        color += refl * fresnelSchlick(saturate(dot(-viewDir, n)), vec3(0.04));
    }
    // ================================================================ OPAQUE SSR
#ifdef SSR_ENABLED
    else {
        vec3 vp; bool isDH;
        float depth = texelFetch(depthtex0, px, 0).r;
        if (getOpaqueView(uv, vp, isDH) && !isDH && depth >= MC_HAND_DEPTH && depth == texelFetch(depthtex1, px, 0).r) {
            vec4 spec = texelFetch(colortex3, px, 0);
            float w = smoothstep(0.30, 0.40, spec.r);
            if (w > 0.0) {
                vec4 albedoRaw = texelFetch(colortex1, px, 0);
                Material m = decodeMaterial(srgbToLinear(albedoRaw.rgb), spec, int(albedoRaw.a * 255.0 + 0.5));
                vec4 nlm = texelFetch(colortex2, px, 0);
                vec3 n = decodeNormal(nlm.rg);
                vec3 viewDir = normalize(vp);
                vec3 r = reflect(viewDir, n);
#ifdef SSR_ROUGH_REFLECTIONS
                if (m.roughness > 0.01) {
                    // Sample a visible microfacet normal; noise is resolved by TAA.
                    mat3 tbn = tbnFromNormal(n);
                    vec3 vT = -viewDir * tbn;
                    vec2 u = vec2(dither, ignT(gl_FragCoord.yx + 11.0));
                    vec3 h = tbn * sampleGGXVNDF(vT, m.roughness, u);
                    r = reflect(viewDir, h);
                    if (dot(r, n) <= 0.0) r = reflect(viewDir, n);
                }
#endif
                float hitMask;
                vec3 refl = traceReflection(vp + n * 0.01, r, nlm.a, dither, hitMask);
                float NdotV = max(dot(n, -viewDir), 1e-4);
                vec3 specW = envBRDFApprox(m.f0, NdotV, m.roughness);
                color += refl * specW * w * texelFetch(colortex12, px, 0).b;
            }
        }
    }
#endif
    outColor = vec4(color, 1.0);
}
#endif
