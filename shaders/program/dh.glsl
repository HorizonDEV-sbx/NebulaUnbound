// =====================================================================================
//  Distant Horizons LODs: dh_terrain writes the same G-buffer as gbuffers_terrain,
//  dh_water writes the same surface data as gbuffers_water. DH has no mc_Entity:
//  `dhMaterialId` (auto-declared by Iris) is mapped to our material ids instead.
// =====================================================================================
#include "/lib/header.glsl"

#ifdef VSH
out vec4 glcolor;
out vec2 lmcoord;
out vec3 viewPos;
out vec3 normalView;
flat out int matId;

void main() {
    glcolor = gl_Color;
    lmcoord = saturate(((gl_TextureMatrix[1] * gl_MultiTexCoord2).xy - 1.0 / 32.0) * 16.0 / 15.0);
#ifdef DIM_END
    lmcoord.y = 1.0;
#endif
    vec4 vp = gl_ModelViewMatrix * gl_Vertex;
    viewPos = vp.xyz;
    normalView = normalize(gl_NormalMatrix * gl_Normal);
    gl_Position = gl_ProjectionMatrix * vp;
    gl_Position.xy += taaJitter() * gl_Position.w;

    matId = MAT_DH;
    if (dhMaterialId == DH_BLOCK_LEAVES || dhMaterialId == DH_BLOCK_GRASS) matId = MAT_LEAVES;
    else if (dhMaterialId == DH_BLOCK_LAVA) matId = MAT_LAVA;
    else if (dhMaterialId == DH_BLOCK_ILLUMINATED) matId = MAT_EMISSIVE;
    else if (dhMaterialId == DH_BLOCK_METAL) matId = MAT_METAL;
    else if (dhMaterialId == DH_BLOCK_WATER) matId = MAT_WATER;
}

#else
in vec4 glcolor;
in vec2 lmcoord;
in vec3 viewPos;
in vec3 normalView;
flat in int matId;

#ifdef PROGRAM_DH_WATER
/* RENDERTARGETS: 0,7 */
layout(location = 0) out vec4 outColor;
layout(location = 1) out vec4 outSurface;
#else
/* RENDERTARGETS: 1,2,3,12 */
layout(location = 0) out vec4 outAlbedo;
layout(location = 1) out vec4 outNormalLm;
layout(location = 2) out vec4 outSpecular;
layout(location = 3) out vec4 outGeo;
#endif

void main() {
    // Vanilla chunks cover the near field; drop LOD fragments there to avoid z-fighting & overdraw.
    if (length(viewPos) < far * 0.85) discard;

    vec4 color = glcolor;
#ifdef DISTANT_HORIZONS_TEXTURES
    if (dh_hasTexture()) {
        vec4 tile = dh_sampleTexture();
        vec3 textured = saturate(color.rgb * tile.rgb * 2.0);
        color.rgb = mix(color.rgb, textured, tile.a);
    }
#endif

#ifdef PROGRAM_DH_WATER
    outColor = vec4(0.0);
    if (matId != MAT_WATER) { outColor = vec4(srgbToLinear(color.rgb) * fetchSkyAmbient(), color.a); }
    outSurface = vec4(encodeNormal(normalView), matId == MAT_WATER ? float(MAT_WATER) / 255.0 : 0.0, lmcoord.y);
#else
    // Tiny procedural variation so LOD terrain doesn't read as flat colour.
    vec3 wp = mat3(gbufferModelViewInverse) * viewPos + cameraPosition;
    float v = hash12(floor(wp.xz + wp.y * 0.37)) * 0.12 + 0.94;
    vec4 spec = vec4(0.15, 0.02, 40.0 / 255.0, 0.0);
    if (matId == MAT_METAL) spec = vec4(0.7, 230.0 / 255.0, 0.0, 0.0);
    if (matId == MAT_LAVA || matId == MAT_EMISSIVE) spec.a = 0.9;
    outAlbedo   = vec4(color.rgb * v, float(matId) / 255.0);
    outNormalLm = vec4(encodeNormal(normalView), lmcoord);
    outSpecular = spec;
    outGeo      = vec4(encodeNormal(normalView), 1.0, 1.0);
#endif
}
#endif
