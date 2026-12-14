// =====================================================================================
//  Voxel world (phase 2).
//
//  Every frame the shadow pass geometry shader writes one texel per terrain block around
//  the player into shadowcolor1 (OpenGL 4.1 friendly: no image stores, no compute).
//
//    volume   : VOXEL_XZ x 64 x VOXEL_XZ blocks, VOXEL_XZ = shadowMapResolution / 16,
//               centred on floor(cameraPosition)
//    layout   : 64 horizontal slices of VOXEL_XZ x VOXEL_XZ, 16 per row, 4 rows
//               -> exactly the bottom quarter of the shadow map (the shadow uses the rest)
//    texel    : rgb = sqrt(albedo) for normal blocks, sqrt(light colour) for light sources
//               a   = flags / 255: bit0 occupied, bit1 solid (stops rays and light),
//                     bits 2-5 emitted light level (0-15)
//
//  "Solid" = a full cube face was rasterized for that block. Torches, flowers, rails,
//  carpets... are occupied but not solid. Several triangles may land on the same texel:
//  the depth test keeps light sources over solid blocks over everything else.
// =====================================================================================
#ifndef VOXEL_GLSL
#define VOXEL_GLSL

const int   VOXEL_XZ   = shadowMapResolution / 16;
const int   VOXEL_Y    = 64;
const ivec3 VOXEL_DIM  = ivec3(VOXEL_XZ, VOXEL_Y, VOXEL_XZ);
const ivec3 VOXEL_HALF = ivec3(VOXEL_XZ / 2, VOXEL_Y / 2, VOXEL_XZ / 2);

#define VOXEL_FLAG_OCCUPIED 1
#define VOXEL_FLAG_SOLID    2

ivec2 voxelTexel(ivec3 v) { return ivec2(v.x + VOXEL_XZ * (v.y % 16), v.z + VOXEL_XZ * (v.y / 16)); }
bool  inVoxelVolume(ivec3 v) { return all(greaterThanEqual(v, ivec3(0))) && all(lessThan(v, VOXEL_DIM)); }

// Player-space position -> voxel coordinate (block containing it).
ivec3 playerToVoxel(vec3 playerPos) { return ivec3(floor(playerPos + fract(cameraPosition))) + VOXEL_HALF; }
// Voxel-space float coordinates (1 unit = 1 block, origin at the volume corner).
vec3  playerToVoxelSpace(vec3 playerPos) { return playerPos + fract(cameraPosition) + vec3(VOXEL_HALF); }
vec3  voxelSpaceToPlayer(vec3 v) { return v - vec3(VOXEL_HALF) - fract(cameraPosition); }

// Light colour of an emitting block (linear, max component 1).
vec3 voxelLightColor(int blockId, vec3 albedo) {
    if (blockId == BLOCK_LAVA || blockId == BLOCK_FIRE || blockId == BLOCK_MAGMA) return vec3(1.0, 0.36, 0.07);
    if (blockId == BLOCK_LIGHT_WARM)  return blackbody(float(BLOCKLIGHT_TEMPERATURE));
    if (blockId == BLOCK_LIGHT_COOL)  return vec3(0.30, 0.78, 1.0);
    if (blockId == BLOCK_LIGHT_RED)   return vec3(1.0, 0.10, 0.03);
    if (blockId == BLOCK_LIGHT_WHITE) return vec3(0.85, 0.72, 1.0);
    // Unlisted light source (modded or new block): saturated version of its own texture.
    vec3 c = albedo / max(maxOf(albedo), 1e-3);
    return mix(blackbody(float(BLOCKLIGHT_TEMPERATURE)), c * c, 0.6);
}

// Fallback light level when Iris does not provide at_midBlock.w.
float voxelIdLightLevel(int blockId) {
    if (blockId == BLOCK_LAVA || blockId == BLOCK_FIRE) return 15.0;
    if (blockId == BLOCK_MAGMA) return 3.0;
    if (blockId == BLOCK_LIGHT_WARM || blockId == BLOCK_LIGHT_COOL || blockId == BLOCK_LIGHT_WHITE) return 14.0;
    if (blockId == BLOCK_LIGHT_RED) return 7.0;
    return 0.0;
}

#ifndef PROGRAM_SHADOW
struct Voxel {
    bool  occupied;
    bool  solid;
    float light;     // 0..1 (level / 15)
    vec3  color;     // albedo, or light colour when light > 0
};
Voxel voxelFetch(ivec3 v) {
    Voxel r;
    vec4 t = inVoxelVolume(v) ? texelFetch(shadowcolor1, voxelTexel(v), 0) : vec4(0.0);
    int f = int(t.a * 255.0 + 0.5);
    r.occupied = (f & VOXEL_FLAG_OCCUPIED) != 0;
    r.solid    = (f & VOXEL_FLAG_SOLID) != 0;
    r.light    = float((f >> 2) & 15) / 15.0;
    r.color    = t.rgb * t.rgb;
    return r;
}

// Amanatides-Woo DDA through the voxel grid. ro/rd in player space.
// Returns true on a solid hit: t = distance, n = face normal (player space).
bool traceVoxels(vec3 ro, vec3 rd, int maxSteps, out float t, out vec3 n, out Voxel hit) {
    vec3 p = playerToVoxelSpace(ro);
    ivec3 cell = ivec3(floor(p));
    vec3 s = vec3(rd.x >= 0.0 ? 1.0 : -1.0, rd.y >= 0.0 ? 1.0 : -1.0, rd.z >= 0.0 ? 1.0 : -1.0);
    vec3 invD = 1.0 / max(abs(rd), vec3(1e-6));
    vec3 tMax = (s * (vec3(cell) - p) + s * 0.5 + 0.5) * invD;
    t = 0.0; n = vec3(0.0);
    hit = Voxel(false, false, 0.0, vec3(0.0));
    for (int i = 0; i < maxSteps; i++) {
        if (tMax.x < tMax.y && tMax.x < tMax.z) { t = tMax.x; tMax.x += invD.x; cell.x += int(s.x); n = vec3(-s.x, 0.0, 0.0); }
        else if (tMax.y < tMax.z)               { t = tMax.y; tMax.y += invD.y; cell.y += int(s.y); n = vec3(0.0, -s.y, 0.0); }
        else                                    { t = tMax.z; tMax.z += invD.z; cell.z += int(s.z); n = vec3(0.0, 0.0, -s.z); }
        if (!inVoxelVolume(cell)) return false;
        hit = voxelFetch(cell);
        if (hit.solid) return true;
    }
    return false;
}
#endif

#endif
