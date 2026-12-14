// =====================================================================================
//  Volumetric fog / light shafts / underwater participating media.
//  March the view ray through a height-falloff medium, sampling the shadow map per step
//  (god rays) and integrating analytically per segment.
// =====================================================================================
#ifndef FOG_GLSL
#define FOG_GLSL

float fogDensityAt(float worldY) {
    float h = max(worldY - FOG_HEIGHT, 0.0);
    float base = 0.0005 + rainStrength * 0.005;      // clear air: ~10% haze at 200 blocks
    float mist = 0.004 * saturate(1.0 - min(sunAngle, 1.0 - sunAngle) * 12.0); // dawn ground mist
    return FOG_DENSITY * (base * exp(-h / 40.0) + mist * exp(-h / 6.0));
}

// Returns rgb inscatter, a = average transmittance (luminance).  `dist` in blocks along rd.
vec4 volumetricFog(vec3 rd, float dist, vec3 lightDir, vec3 lightE, vec3 ambient, float skyExposure, float dither) {
    bool underwater = isEyeInWater == 1;
    float maxD = underwater ? min(dist, 48.0) : min(dist, min(shadowDistance, 256.0));
    float stepLen = maxD / float(VL_STEPS);
    float mu = dot(rd, lightDir);
    float phase = underwater ? phaseHG(mu, 0.7) : mix(phaseHG(mu, 0.65), phaseHG(mu, -0.2), 0.25);

    vec3 T = vec3(1.0), L = vec3(0.0);
    for (int i = 0; i < VL_STEPS; i++) {
        float t = (float(i) + dither) * stepLen;
        vec3 p = rd * t;
        vec3 sigmaS, sigmaE;
        if (underwater) {
            sigmaS = WATER_SIGMA_S * 4.0;
            sigmaE = waterAbsorption() + sigmaS;
        } else {
            float d = fogDensityAt(p.y + cameraPosition.y);
            sigmaS = vec3(d);
            sigmaE = vec3(d * 1.05);
        }
        vec3 shadow = shadowSimple(p);
        vec3 Ls = lightE * shadow * phase + ambient * skyExposure * 0.0795775 * 4.0;
        vec3 stepT = exp(-sigmaE * stepLen);
        L += T * Ls * sigmaS * (1.0 - stepT) / max(sigmaE, 1e-7);
        T *= stepT;
    }

    // Remainder beyond the shadowed range: unshadowed analytic aerial perspective.
    // Sky pixels: the sky LUT already contains the whole atmosphere. Adding this layer
    // again on top turned the horizon into a thick grey (and pink at dusk) wall.
    if (!underwater && dist > maxD && dist < 1e5) {
        float remain = min(dist, far * 4.0) - maxD;
        float yMid = cameraPosition.y + rd.y * (maxD + remain * 0.5);
        float d = fogDensityAt(yMid) * 0.35;
        float stepT = exp(-d * remain);
        L += T * (lightE * phase * skyExposure + ambient * skyExposure * 0.32) * (1.0 - stepT);
        T *= stepT;
    }
    return vec4(L, dot(T, vec3(0.333)));
}

#endif
