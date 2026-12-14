// =====================================================================================
//  Shadow pass: distorted shadow map + colored translucent transmission + water caustics,
//  and (phase 2) voxelization of the terrain around the player.
//  Also used for dh_shadow (PROGRAM_DH_SHADOW, no geometry shader, no voxels).
//
//  shadow.vsh -> shadow.gsh -> shadow.fsh
//    The geometry shader emits every triangle unchanged into the shadow map, then, for
//    terrain inside the voxel volume, one extra tiny quad covering that block's texel in
//    the voxel area of shadowcolor1 (bottom quarter of the map, see lib/voxel.glsl).
// =====================================================================================
#include "/lib/header.glsl"
#include "/lib/noise.glsl"
#include "/lib/waving.glsl"
#include "/lib/shadows.glsl"
#include "/lib/water.glsl"
#include "/lib/voxel.glsl"

// =====================================================================================
#ifdef VSH
#ifndef PROGRAM_DH_SHADOW
in vec4 mc_Entity;
in vec2 mc_midTexCoord;
in vec4 at_midBlock;
#endif

#ifdef PROGRAM_SHADOW
out vec2 vTexcoord;
out vec4 vGlcolor;
out vec3 vWorldPos;
flat out int vBlockId;
out vec4 vVoxel;      // xyz voxel coordinate, w = eligible + 2 * fullCorner + 4 * lightLevel
out vec2 vMidTex;
  #define O_TEXCOORD vTexcoord
  #define O_GLCOLOR  vGlcolor
  #define O_WORLDPOS vWorldPos
  #define O_BLOCKID  vBlockId
#else
out vec2 texcoord;
out vec4 glcolor;
out vec3 worldPos;
flat out int blockId;
  #define O_TEXCOORD texcoord
  #define O_GLCOLOR  glcolor
  #define O_WORLDPOS worldPos
  #define O_BLOCKID  blockId
#endif

void main() {
    O_TEXCOORD = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    O_GLCOLOR = gl_Color;
#ifdef PROGRAM_DH_SHADOW
    int id = dhMaterialId == DH_BLOCK_WATER ? BLOCK_WATER : 0;
#else
    int id = int(mc_Entity.x + 0.5);
#endif
    O_BLOCKID = id;
    vec3 playerPos = (shadowModelViewInverse * (gl_ModelViewMatrix * gl_Vertex)).xyz;

#ifdef PROGRAM_SHADOW
    vMidTex = mc_midTexCoord;
    vVoxel = vec4(0.0);
  #ifdef NU_VOXELIZE
    // at_midBlock = offset from this vertex to its block centre, in 1/64 block. Zero for
    // anything that is not terrain (entities, block entities, hand).
    vec3 mid = at_midBlock.xyz / 64.0;
    bool terrain = dot(mid, mid) > 1e-4;
    #ifdef MC_RENDER_STAGE_TERRAIN_TRANSLUCENT
    terrain = terrain && renderStage != MC_RENDER_STAGE_TERRAIN_TRANSLUCENT;
    #endif
    terrain = terrain && id != BLOCK_WATER && !(id >= BLOCK_GLASS && id <= BLOCK_SLIME);
    ivec3 v = playerToVoxel(playerPos + mid);
    if (terrain && inVoxelVolume(v)) {
        float corner = all(greaterThan(abs(mid), vec3(0.49))) ? 1.0 : 0.0;
    #ifdef IRIS_FEATURE_BLOCK_EMISSION_ATTRIBUTE
        float level = clamp(floor(at_midBlock.w + 0.5), 0.0, 15.0);
    #else
        float level = voxelIdLightLevel(id);
    #endif
        vVoxel = vec4(vec3(v), 1.0 + 2.0 * corner + 4.0 * level);
    }
  #endif
#endif

#if defined WAVING_PLANTS && !defined PROGRAM_DH_SHADOW
    if (isWavingBlock(id))
        playerPos += windOffset(playerPos + cameraPosition, id, O_TEXCOORD.y < mc_midTexCoord.y);
#endif
    O_WORLDPOS = playerPos + cameraPosition;
    gl_Position = vec4(shadowNdcToMap(distortShadowNDC(playerToShadowClip(playerPos))), 1.0);
}
#endif

// =====================================================================================
#ifdef GSH
layout(triangles) in;
layout(triangle_strip, max_vertices = 7) out;

in vec2 vTexcoord[];
in vec4 vGlcolor[];
in vec3 vWorldPos[];
flat in int vBlockId[];
in vec4 vVoxel[];
in vec2 vMidTex[];

out vec2 texcoord;
out vec4 glcolor;
out vec3 worldPos;
flat out int blockId;
flat out int voxelPass;
flat out vec4 voxelInfo;
flat out vec2 midTex;

void main() {
    // 1. The triangle itself, into the shadow map.
    for (int i = 0; i < 3; i++) {
        gl_Position = gl_in[i].gl_Position;
        texcoord = vTexcoord[i]; glcolor = vGlcolor[i]; worldPos = vWorldPos[i]; blockId = vBlockId[i];
        voxelPass = 0; voxelInfo = vec4(0.0); midTex = vec2(0.0);
        EmitVertex();
    }
    EndPrimitive();

#ifdef NU_VOXELIZE
    // 2. Its block, as a quad covering exactly one voxel texel.
    int f0 = int(vVoxel[0].w + 0.5), f1 = int(vVoxel[1].w + 0.5), f2 = int(vVoxel[2].w + 0.5);
    if ((f0 & 1) == 0) return;
    int id = vBlockId[0];
    int level = f0 >> 2;
    bool fullFace = ((f0 & f1 & f2) & 2) != 0;          // all 3 vertices on block corners
    bool solidKind = !(id >= BLOCK_PLANT && id <= BLOCK_TALL_UPPER) && id != BLOCK_SSS && id != BLOCK_FIRE;
    bool solid = fullFace && solidKind && level == 0;
    int flags = VOXEL_FLAG_OCCUPIED | (solid ? VOXEL_FLAG_SOLID : 0) | (level << 2);
    // Depth = priority when several triangles of a block disagree: light > solid > partial.
    float z = level > 0 ? -0.9 : (solid ? -0.5 : 0.0);

    ivec3 v = ivec3(vVoxel[0].xyz + 0.5);
    vec2 c = (vec2(voxelTexel(v)) + 0.5) / float(shadowMapResolution) * 2.0 - 1.0;
    float h = 0.9 / float(shadowMapResolution);           // 0.45 texel: covers only its centre
    vec4 info = vec4((vGlcolor[0].rgb + vGlcolor[1].rgb + vGlcolor[2].rgb) / 3.0, float(flags));
    for (int k = 0; k < 4; k++) {
        vec2 o = vec2((k & 1) == 0 ? -h : h, (k & 2) == 0 ? -h : h);
        gl_Position = vec4(c + o, z, 1.0);
        texcoord = vTexcoord[0]; glcolor = vGlcolor[0]; worldPos = vWorldPos[0]; blockId = id;
        voxelPass = 1; voxelInfo = info; midTex = vMidTex[0];
        EmitVertex();
    }
    EndPrimitive();
#endif
}
#endif

// =====================================================================================
#ifdef FSH
uniform sampler2D gtexture;
in vec2 texcoord;
in vec4 glcolor;
in vec3 worldPos;
flat in int blockId;
#ifdef PROGRAM_SHADOW
flat in int voxelPass;
flat in vec4 voxelInfo;
flat in vec2 midTex;
#endif

#if defined PROGRAM_SHADOW && defined NU_VOXELIZE
/* RENDERTARGETS: 0,1 */
layout(location = 0) out vec4 outColor;
layout(location = 1) out vec4 outVoxel;
#else
/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;
#endif

void main() {
#if defined PROGRAM_SHADOW && defined NU_VOXELIZE
    outVoxel = vec4(0.0);
    if (voxelPass == 1) {
        // Average colour of the block face: a high mip of its texture, times the biome tint.
        vec3 albedo = srgbToLinear(textureLod(gtexture, midTex, 4.0).rgb * voxelInfo.rgb);
        int flags = int(voxelInfo.a + 0.5);
        vec3 c = ((flags >> 2) & 15) > 0 ? voxelLightColor(blockId, albedo) : albedo;
        outColor = vec4(1.0);
        outVoxel = vec4(sqrt(saturate(c)), voxelInfo.a / 255.0);
        return;
    }
#endif
#ifdef NU_VOXELIZE
    // Geometry beyond the shadow range must not spill into the voxel area.
    if (gl_FragCoord.y < float(shadowMapResolution) * (1.0 - SHADOW_MAP_Y_SCALE)) discard;
#endif

#ifdef PROGRAM_DH_SHADOW
    vec4 albedo = glcolor;
#else
    vec4 albedo = texture(gtexture, texcoord) * glcolor;
#endif
    if (blockId == BLOCK_WATER) {
        vec3 tint = exp(-WATER_SIGMA_A * WATER_ABSORPTION * 1.5);   // ~1.5 blocks of water
#ifdef WATER_CAUSTICS
        // Caustics = ratio of surface area before / after refraction (light convergence).
        // Uses screen-space derivatives of the shadow raster — free, and resolution-adaptive.
        vec3 L = mat3(shadowModelViewInverse) * vec3(0.0, 0.0, 1.0);
        vec3 n = waterNormal(worldPos.xz);
        vec3 r = refract(-L, n, 1.0 / 1.333);
        vec3 hit = worldPos + r * (2.5 / max(-r.y, 0.1));
        float a0 = length(cross(dFdx(worldPos), dFdy(worldPos)));
        float a1 = length(cross(dFdx(hit), dFdy(hit)));
        float c = clamp(a0 / max(a1, 1e-6), 0.2, 4.0);
        tint *= c;
#endif
        outColor = vec4(tint, 1.0);
        return;
    }
    if (albedo.a < 0.1) discard;
    // Stained glass: transmission tint grows with opacity.
    outColor = vec4(mix(vec3(1.0), srgbToLinear(albedo.rgb), sqrt(albedo.a)), 1.0);
}
#endif
