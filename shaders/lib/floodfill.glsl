// =====================================================================================
//  Colored block light volume (phase 2).
//
//  64 x 64 x 64 blocks around the player, stored in colortex9 (512x512 area, 8x8 tiles of
//  64x64, one tile per Y slice). `prepare1` spreads light one block per frame from the
//  light sources found in the voxel world, through non-solid voxels, keeping each source's
//  colour (torch orange, soul fire cyan, redstone red...).
//
//  Value = light colour * level, decaying ~15% per block: a torch reaches ~14 blocks, like
//  vanilla. The lighting pass keeps the vanilla lightmap for the INTENSITY (exact occlusion,
//  works everywhere) and takes only the COLOUR from this volume.
// =====================================================================================
#ifndef FLOODFILL_GLSL
#define FLOODFILL_GLSL

const int FLOOD_SIZE = 64;
const int FLOOD_HALF = 32;

ivec2 floodTexel(ivec3 f) { return ivec2(f.x + FLOOD_SIZE * (f.y % 8), f.z + FLOOD_SIZE * (f.y / 8)); }
ivec3 floodCoord(ivec2 px) { return ivec3(px.x % FLOOD_SIZE, px.x / FLOOD_SIZE + 8 * (px.y / FLOOD_SIZE), px.y % FLOOD_SIZE); }
bool  inFlood(ivec3 f) { return all(greaterThanEqual(f, ivec3(0))) && all(lessThan(f, ivec3(FLOOD_SIZE))); }

vec3 floodFetch(ivec3 f) { return inFlood(f) ? texelFetch(colortex9, floodTexel(f), 0).rgb : vec3(0.0); }

// Trilinear sample at a player-space position (8 fetches: Y slices are not adjacent in 2D).
vec3 sampleFlood(vec3 playerPos) {
    vec3 p = playerPos + fract(cameraPosition) + float(FLOOD_HALF) - 0.5;
    ivec3 i = ivec3(floor(p));
    vec3 t = p - vec3(i);
    vec3 c00 = mix(floodFetch(i),                  floodFetch(i + ivec3(1, 0, 0)), t.x);
    vec3 c10 = mix(floodFetch(i + ivec3(0, 1, 0)), floodFetch(i + ivec3(1, 1, 0)), t.x);
    vec3 c01 = mix(floodFetch(i + ivec3(0, 0, 1)), floodFetch(i + ivec3(1, 0, 1)), t.x);
    vec3 c11 = mix(floodFetch(i + ivec3(0, 1, 1)), floodFetch(i + ivec3(1, 1, 1)), t.x);
    return mix(mix(c00, c10, t.y), mix(c01, c11, t.y), t.z);
}

// Block light (radiance scale of the lighting pass) where there is no lightmap: GI ray hits.
// flood = colour * m, m ~ 0.85^distance; m^2 extra matches blockFalloff()'s inverse-square shape.
vec3 floodBlockLight(vec3 playerPos) {
    vec3 f = sampleFlood(playerPos);
    float m = maxOf(f);
    return f * m * m * BLOCKLIGHT_STRENGTH;
}

// Colour for the lightmap-driven block light: same luminance as `base`, hue from the volume.
vec3 floodTint(vec3 playerPos, vec3 base) {
    vec3 f = sampleFlood(playerPos);
    float m = maxOf(f);
    if (m < 1e-4) return base;
    vec3 hue = f / max(luminance(f), 1e-5) * luminance(base);
    hue = mix(vec3(luminance(hue)), hue, COLORED_LIGHT_SATURATION);
    return mix(base, max(hue, vec3(0.0)), smoothstep(0.0, 0.04, m));
}

#endif
