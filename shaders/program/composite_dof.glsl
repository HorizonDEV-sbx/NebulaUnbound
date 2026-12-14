// =====================================================================================
//  composite4: Physically based depth of field.
//  Thin-lens circle of confusion from focal length, f-stop and a 36 mm sensor; focus on the
//  screen centre (centerDepthSmooth). Gather on a Vogel disk with scatter-as-gather weights
//  (a sample only contributes if ITS CoC reaches this pixel) → no sharp-object halos.
// =====================================================================================
#include "/lib/header.glsl"

#ifdef VSH
out vec2 uv;
flat out float focusDist;
void main() {
    gl_Position = ftransform(); uv = gl_MultiTexCoord0.xy;
    focusDist = linearizeDepthExact(centerDepthSmooth);
}
#else
in vec2 uv;
flat in float focusDist;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

float cocPixels(float depth) {
    if (depth < MC_HAND_DEPTH) return 0.0;
    float z = linearizeDepthExact(depth) * 1000.0;     // mm
    float s = max(focusDist * 1000.0, DOF_FOCAL_LENGTH + 1.0);
    float f = DOF_FOCAL_LENGTH;
    float coc = abs(f * f * (z - s)) / (DOF_APERTURE * z * (s - f)); // mm on sensor
    return min(coc / 36.0 * viewWidth, 32.0);
}

void main() {
    vec3 center = texelFetch(colortex0, ivec2(gl_FragCoord.xy), 0).rgb;
    float cocC = cocPixels(texelFetch(depthtex0, ivec2(gl_FragCoord.xy), 0).r);
    float maxR = max(cocC, 1.0);
    // Look a bit further than our own CoC so blurry foreground can bleed over sharp background.
    float searchR = min(maxR * 1.5 + 2.0, 32.0);
    float phi = ign(gl_FragCoord.xy) * TAU;

    vec3 sum = center; float wsum = 1.0;
    for (int i = 0; i < DOF_SAMPLES; i++) {
        vec2 o = vogelDisk(i, DOF_SAMPLES, phi) * searchR;
        o.x /= DOF_ANAMORPHIC;
        vec2 suv = uv + o / viewSize();
        float sd = textureLod(depthtex0, suv, 0.0).r;
        float cocS = cocPixels(sd);
        float r = length(o);
        // background samples can't bleed onto sharper foreground: use min CoC when behind us
        float eff = linearizeDepthExact(sd) > linearizeDepthExact(texelFetch(depthtex0, ivec2(gl_FragCoord.xy), 0).r) ? min(cocS, cocC) : cocS;
        float w = saturate(eff - r + 1.0);
        vec3 c = textureLod(colortex0, suv, 0.0).rgb;
        w *= 1.0 + luminance(c) * 0.02;                // slight highlight boost -> bright bokeh
        sum += c * w; wsum += w;
    }
    outColor = vec4(sum / wsum, 1.0);
}
#endif
