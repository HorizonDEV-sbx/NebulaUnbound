// =====================================================================================
//  Forward pass for translucents drawn after deferred lighting:
//  water (surface data only — shaded in `composite`), glass, particles, rain, held translucents.
// =====================================================================================
#include "/lib/header.glsl"
#include "/lib/noise.glsl"
#include "/lib/atmosphere.glsl"
#include "/lib/brdf.glsl"
#include "/lib/shadows.glsl"
#include "/lib/water.glsl"

#ifdef VSH // ============================================================== VERTEX
in vec4 mc_Entity;
in vec4 at_tangent;

out vec2 texcoord;
out vec2 lmcoord;
out vec4 glcolor;
out vec3 viewPos;
out vec3 playerPos;
out vec3 normalView;
flat out int blockId;
// Per-draw lighting constants: fetched once per vertex instead of once per fragment.
flat out vec3 lightE;
flat out vec3 lightDirView;
flat out vec3 skyAmbient;

void main() {
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    lmcoord  = saturate(((gl_TextureMatrix[1] * gl_MultiTexCoord1).xy - 1.0 / 32.0) * 16.0 / 15.0);
#ifdef DIM_END
    lmcoord.y = 1.0;
#endif
    glcolor  = gl_Color;
    blockId  = int(mc_Entity.x + 0.5);
    vec4 vp = gl_ModelViewMatrix * gl_Vertex;
    viewPos = vp.xyz;
    playerPos = viewToPlayer(vp.xyz);
    normalView = normalize(gl_NormalMatrix * gl_Normal);
    gl_Position = gl_ProjectionMatrix * vp;
    gl_Position.xy += taaJitter() * gl_Position.w;

    lightE = sunAngle < 0.5 ? fetchSunColor() : fetchMoonColor();
    lightDirView = normalize(shadowLightPosition);
    skyAmbient = fetchSkyAmbient();
}

#else // ================================================================== FRAGMENT
uniform sampler2D gtexture;

in vec2 texcoord;
in vec2 lmcoord;
in vec4 glcolor;
in vec3 viewPos;
in vec3 playerPos;
in vec3 normalView;
flat in int blockId;
flat in vec3 lightE;
flat in vec3 lightDirView;
flat in vec3 skyAmbient;

#ifdef PROGRAM_WATER
/* RENDERTARGETS: 0,7 */
layout(location = 1) out vec4 outSurface;   // normal oct, mask, skylight
#else
/* RENDERTARGETS: 0 */
#endif
layout(location = 0) out vec4 outColor;

void main() {
    vec4 albedo = texture(gtexture, texcoord) * glcolor;

#ifdef PROGRAM_WATER
    if (blockId == BLOCK_WATER) {
        vec3 geoWorld = mat3(gbufferModelViewInverse) * normalView;
        vec3 nWorld = geoWorld.y > 0.5 ? waterNormal(playerPos.xz + cameraPosition.xz) : geoWorld;
        vec3 n = mat3(gbufferModelView) * nWorld;
        outColor   = vec4(0.0);                              // leave the lit scene untouched
        outSurface = vec4(encodeNormal(n), float(MAT_WATER) / 255.0, lmcoord.y);
        return;
    }
#endif
    if (albedo.a < 0.01) discard;

    // ---- Simple but energy-consistent forward lighting
    vec3 lin = srgbToLinear(albedo.rgb);
    vec3 n = normalView;
#ifdef PROGRAM_WEATHER
    n = normalize(upPosition);
#endif
    float NdotL = saturate(dot(n, lightDirView));
    vec3 geoWorld = mat3(gbufferModelViewInverse) * n;
    float dither = ignT(gl_FragCoord.xy);
    vec3 shadow = vec3(smoothstep(0.85, 0.95, lmcoord.y));
    if (length(playerPos) < shadowDistance * 0.95)
        shadow = computeShadow(playerPos, geoWorld, max(NdotL, 0.3), dither, false).light;

    vec3 blockCol = blackbody(float(BLOCKLIGHT_TEMPERATURE)) * BLOCKLIGHT_STRENGTH;
    float blockI = pow(lmcoord.x, 4.0) * 0.6 + lmcoord.x / (1.0 + sqr((1.0 - lmcoord.x) * 15.0) * 0.35) * 0.4;

    float wrap = 1.0;
#if defined PROGRAM_TEXTURED || defined PROGRAM_WEATHER
    wrap = 0.5;                                          // particles: half-lambert-ish, view independent
    NdotL = mix(NdotL, 1.0, 0.5);
#endif
    vec3 light = lightE * shadow * NdotL / PI
               + skyAmbient * sqr(lmcoord.y) * wrap
               + blockCol * blockI
               + MIN_LIGHT;
    vec3 color = lin * light;

    // Glass gloss: analytic sun highlight (reflections of the scene are added in composite)
    if (blockId == BLOCK_GLASS || blockId == BLOCK_STAINED_GLASS || blockId == BLOCK_ICE) {
        Material m = decodeMaterial(lin, vec4(0.98, 0.04, 0.0, 0.0), MAT_GLASS);
        vec3 specL;
        directBRDF(n, -normalize(viewPos), lightDirView, m, specL);
        color += specL * lightE * shadow;
    }
#ifdef PROGRAM_WEATHER
    albedo.a *= 0.35;
    color = mix(color, skyAmbient * 1.5, 0.5);
#endif
    if (blockId == BLOCK_SLIME) albedo.a = max(albedo.a, 0.7);

    outColor = vec4(color, albedo.a);
#ifdef PROGRAM_WATER
    float mask = (blockId == BLOCK_GLASS || blockId == BLOCK_STAINED_GLASS || blockId == BLOCK_ICE) ? float(MAT_GLASS) : 0.0;
    outSurface = vec4(encodeNormal(n), mask / 255.0, lmcoord.y);
#endif
}
#endif
