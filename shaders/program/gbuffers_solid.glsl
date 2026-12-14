// =====================================================================================
//  Opaque G-buffer writer: terrain, entities, block entities, hand, basic geometry.
//  Program flavour selected by PROGRAM_* defines in the root entry file.
//
//  Vertex stage does: TBN, wind, TAA jitter, normalized lightmap, POM atlas tile bounds.
//  Fragment stage does: POM, LabPBR fetch, auto-PBR, rain puddles, packing.
// =====================================================================================
#include "/lib/header.glsl"
#include "/lib/waving.glsl"
#include "/lib/noise.glsl"

#ifdef VSH // ============================================================== VERTEX

in vec4 mc_Entity;
in vec2 mc_midTexCoord;
in vec4 at_tangent;

out vec2 texcoord;
out vec2 lmcoord;
out vec4 glcolor;
out vec3 viewPos;
out vec3 playerPos;
out mat3 tbn;           // view-space tangent frame
flat out int blockId;
flat out vec4 tileInfo; // atlas tile origin (xy) and size (zw) for POM wrapping

void main() {
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    lmcoord  = saturate(((gl_TextureMatrix[1] * gl_MultiTexCoord1).xy - 1.0 / 32.0) * 16.0 / 15.0);
#ifdef DIM_END
    lmcoord.y = 1.0;
#endif
    glcolor  = gl_Color;
    blockId  = int(mc_Entity.x + 0.5);

    vec4 vp = gl_ModelViewMatrix * gl_Vertex;
    playerPos = viewToPlayer(vp.xyz);
#if defined PROGRAM_TERRAIN && defined WAVING_PLANTS
    if (isWavingBlock(blockId)) {
        bool top = texcoord.y < mc_midTexCoord.y;
        playerPos += windOffset(playerPos + cameraPosition, blockId, top);
        vp.xyz = playerToView(playerPos);
    }
#endif
    viewPos = vp.xyz;
    gl_Position = gl_ProjectionMatrix * vp;
    gl_Position.xy += taaJitter() * gl_Position.w;

    vec3 n = normalize(gl_NormalMatrix * gl_Normal);
    vec3 t = normalize(gl_NormalMatrix * at_tangent.xyz);
    vec3 b = normalize(gl_NormalMatrix * cross(at_tangent.xyz, gl_Normal) * sign(at_tangent.w));
    tbn = mat3(t, b, n);

    vec2 mid = (gl_TextureMatrix[0] * vec4(mc_midTexCoord, 0.0, 1.0)).xy;
    vec2 halfSize = abs(texcoord - mid);
    tileInfo = vec4(mid - halfSize, halfSize * 2.0);
}

#else // ================================================================== FRAGMENT

uniform sampler2D gtexture;
uniform sampler2D normals;
uniform sampler2D specular;

in vec2 texcoord;
in vec2 lmcoord;
in vec4 glcolor;
in vec3 viewPos;
in vec3 playerPos;
in mat3 tbn;
flat in int blockId;
flat in vec4 tileInfo;

/* RENDERTARGETS: 1,2,3,12 */
layout(location = 0) out vec4 outAlbedo;
layout(location = 1) out vec4 outNormalLm;
layout(location = 2) out vec4 outSpecular;
layout(location = 3) out vec4 outGeo;

// ---------------------------------------------------------------- Parallax occlusion mapping
#if defined PROGRAM_TERRAIN && defined POM_ENABLED
vec2 wrapTile(vec2 uv) { return tileInfo.xy + fract((uv - tileInfo.xy) / tileInfo.zw) * tileInfo.zw; }

// Steps through the height field (normal.a) along the tangent-space view ray.
vec2 parallaxMapping(vec2 uv, vec3 viewTS, vec2 dx, vec2 dy, out float depthOut) {
    float fade = saturate(1.0 - length(viewPos) / POM_DISTANCE);
    depthOut = 0.0;
    if (fade <= 0.0 || textureGrad(normals, uv, dx, dy).a >= 0.999) return uv;
    vec2 delta = viewTS.xy / max(-viewTS.z, 0.05) * POM_DEPTH * fade * tileInfo.zw / float(POM_SAMPLES);
    float layer = 1.0 / float(POM_SAMPLES);
    float h = 1.0, sampleH = textureGrad(normals, uv, dx, dy).a;
    vec2 cur = uv;
    for (int i = 0; i < POM_SAMPLES && sampleH < h; i++) {
        h -= layer;
        cur += delta;
        sampleH = textureGrad(normals, wrapTile(cur), dx, dy).a;
    }
    // Linear interpolation between the last two layers (relief-mapping refinement).
    float after = sampleH - h, before = textureGrad(normals, wrapTile(cur - delta), dx, dy).a - (h + layer);
    float w = after / (after - before + 1e-6);
    cur = mix(cur, cur - delta, saturate(w));
    depthOut = (1.0 - h) * POM_DEPTH * fade;
    return wrapTile(cur);
}
#endif

void main() {
    vec2 uv = texcoord;
    vec2 dx = dFdx(texcoord), dy = dFdy(texcoord);

#if defined PROGRAM_TERRAIN && defined POM_ENABLED
    vec3 viewTS = normalize(viewPos) * tbn;   // == transpose(tbn) * viewDir
    float pomDepth;
    uv = parallaxMapping(uv, viewTS, dx, dy, pomDepth);
#endif

#ifdef NO_TEXTURE
    vec4 albedo = glcolor;
#else
    vec4 albedo = textureGrad(gtexture, uv, dx, dy);
  #ifdef PROGRAM_TERRAIN
    albedo.rgb *= glcolor.rgb;            // separateAo: glcolor.a carries vanilla AO for terrain
    float vanillaAO = glcolor.a;
  #else
    albedo *= glcolor;
    float vanillaAO = 1.0;
  #endif
#endif
#ifdef NO_TEXTURE
    float vanillaAO = 1.0;
#endif
    if (albedo.a < 0.1) discard;

#ifdef PROGRAM_ENTITIES
    albedo.rgb = mix(albedo.rgb, entityColor.rgb, entityColor.a);   // hurt flash
#endif

    // ---- Normal map (LabPBR: rg = normal xy, b = AO, a = height)
    vec3 geoN = tbn[2];
    vec3 n = geoN;
    float texAO = 1.0;
#if defined NORMAL_MAPPING && !defined NO_TEXTURE
    vec4 nt = textureGrad(normals, uv, dx, dy);
    vec3 nTS = vec3(nt.xy * 2.0 - 1.0, 0.0);
    nTS.z = sqrt(saturate(1.0 - dot(nTS.xy, nTS.xy)));
    n = normalize(tbn * nTS);
    texAO = nt.b;
#endif

    // ---- Specular map
    vec4 spec = vec4(0.0);
#if defined SPECULAR_MAPPING && !defined NO_TEXTURE
    spec = textureGrad(specular, uv, dx, dy);
#endif
#if defined PROGRAM_TERRAIN && defined AUTO_PBR
    if (spec == vec4(0.0)) spec = autoPBR(blockId, albedo.rgb);
#endif

    // ---- Material id
    int matId = MAT_DEFAULT;
#if defined PROGRAM_TERRAIN
    if (blockId == BLOCK_LEAVES) matId = MAT_LEAVES;
    else if (isSSSBlock(blockId)) matId = MAT_FOLIAGE;
    else if (blockId == BLOCK_LAVA) matId = MAT_LAVA;
    else if (isEmissiveBlock(blockId)) matId = MAT_EMISSIVE;
    else if (blockId >= BLOCK_METAL_IRON && blockId <= BLOCK_METAL_COPPER) matId = MAT_METAL;
    if (spec.a == 0.0) spec.a = autoEmission(blockId, albedo.rgb) * 254.0 / 255.0;
#elif defined PROGRAM_ENTITIES || defined PROGRAM_BLOCK
    matId = MAT_ENTITY;
#elif defined PROGRAM_HAND
    matId = MAT_HAND;
#endif
#ifdef PROGRAM_EMISSIVE_SOLID
    spec.a = 254.0 / 255.0;   // glowing entities
#endif

    // ---- Rain: porous darkening + puddles on sky-exposed, upward-facing surfaces
#if defined PROGRAM_TERRAIN && defined RAIN_PUDDLES
    if (wetness > 0.001) {
        vec3 worldN = mat3(gbufferModelViewInverse) * geoN;
        float exposed = smoothstep(0.86, 0.96, lmcoord.y);
        float wet = wetness * exposed;
        int b = int(spec.b * 255.0 + 0.5);
        float porosity = b <= 64 ? float(b) / 64.0 : 0.0;
        // Porous materials soak up water: darker and more saturated (water fills micro-gaps).
        albedo.rgb = pow(albedo.rgb, vec3(1.0 + wet * porosity * 0.6)) * (1.0 - wet * porosity * 0.25);
        vec2 wp = (playerPos + cameraPosition).xz;
        float puddle = noise2D(wp * 0.35) * 0.6 + noise2D(wp * 1.1) * 0.4;
        puddle = smoothstep(1.0 - PUDDLE_AMOUNT * 0.75, 1.05 - PUDDLE_AMOUNT * 0.6, puddle);
        puddle *= saturate(worldN.y * 4.0 - 3.0) * wet;
        float wetSmooth = mix(spec.r, 0.82, wet * 0.6);           // wet film everywhere exposed
        spec.r = mix(wetSmooth, 0.97, puddle);
        if (spec.g * 255.0 < 229.5) spec.g = max(spec.g, 0.02 * puddle);
        n = normalize(mix(n, geoN, puddle));                        // standing water is flat
        texAO = mix(texAO, 1.0, puddle);
    }
#endif

    outAlbedo   = vec4(albedo.rgb, float(matId) / 255.0);
    outNormalLm = vec4(encodeNormal(n), lmcoord);
    outSpecular = spec;
    outGeo      = vec4(encodeNormal(geoN), vanillaAO * texAO, 1.0);
}

#endif
