// Material ids, block-id mapping (block.properties) and LabPBR 1.3 decoding.
#ifndef MATERIALS_GLSL
#define MATERIALS_GLSL

// ---- G-buffer material ids (stored as id/255 in colortex1.a)
#define MAT_DEFAULT  0
#define MAT_FOLIAGE  1
#define MAT_LEAVES   2
#define MAT_WATER    3
#define MAT_GLASS    4
#define MAT_EMISSIVE 5
#define MAT_HAND     6
#define MAT_ENTITY   7
#define MAT_DH       8
#define MAT_ICE      9
#define MAT_LAVA     10
#define MAT_METAL    11

// ---- block.properties ids (mc_Entity.x)
#define BLOCK_PLANT          10001
#define BLOCK_TALL_LOWER     10002
#define BLOCK_TALL_UPPER     10003
#define BLOCK_LEAVES         10004
#define BLOCK_SSS            10005
#define BLOCK_WATER          10010
#define BLOCK_GLASS          10020
#define BLOCK_STAINED_GLASS  10021
#define BLOCK_ICE            10022
#define BLOCK_SLIME          10023
#define BLOCK_LAVA           10030
#define BLOCK_FIRE           10031
#define BLOCK_MAGMA          10046
#define BLOCK_LIGHT_WARM     10032
#define BLOCK_LIGHT_COOL     10033
#define BLOCK_LIGHT_RED      10034
#define BLOCK_LIGHT_WHITE    10035
#define BLOCK_METAL_IRON     10040
#define BLOCK_METAL_GOLD     10041
#define BLOCK_METAL_COPPER   10042
#define BLOCK_POLISHED       10043
#define BLOCK_SNOW           10044
#define BLOCK_SAND           10045

bool isWavingBlock(int id) { return id >= BLOCK_PLANT && id <= BLOCK_LEAVES; }
bool isSSSBlock(int id)    { return id >= BLOCK_PLANT && id <= BLOCK_SSS; }
bool isEmissiveBlock(int id) { return id >= BLOCK_LAVA && id <= BLOCK_LIGHT_WHITE; }

// Distant Horizons mini-ids (Iris defines these when DH is present; fallback keeps files compiling)
#ifndef DH_BLOCK_WATER
#define DH_BLOCK_UNKNOWN 0
#define DH_BLOCK_LEAVES 1
#define DH_BLOCK_STONE 2
#define DH_BLOCK_WOOD 3
#define DH_BLOCK_METAL 4
#define DH_BLOCK_DIRT 5
#define DH_BLOCK_LAVA 6
#define DH_BLOCK_DEEPSLATE 7
#define DH_BLOCK_SNOW 8
#define DH_BLOCK_SAND 9
#define DH_BLOCK_TERRACOTTA 10
#define DH_BLOCK_NETHER_STONE 11
#define DH_BLOCK_WATER 12
#define DH_BLOCK_GRASS 13
#define DH_BLOCK_AIR 14
#define DH_BLOCK_ILLUMINATED 15
#endif

struct Material {
    vec3  albedo;      // linear
    float roughness;   // GGX alpha = (1 - perceptual smoothness)^2
    float smoothness;  // perceptual
    vec3  f0;
    bool  metal;
    float porosity;
    float sss;
    float emission;
    int   id;
};

// Measured F0 for LabPBR hardcoded metals 230..237 (linear RGB)
vec3 labMetalF0(int i) {
    if (i == 0) return vec3(0.531, 0.512, 0.496); // iron
    if (i == 1) return vec3(0.944, 0.776, 0.373); // gold
    if (i == 2) return vec3(0.912, 0.914, 0.920); // aluminium
    if (i == 3) return vec3(0.556, 0.554, 0.554); // chrome
    if (i == 4) return vec3(0.926, 0.721, 0.504); // copper
    if (i == 5) return vec3(0.632, 0.626, 0.641); // lead
    if (i == 6) return vec3(0.679, 0.642, 0.588); // platinum
    return            vec3(0.962, 0.949, 0.922);  // silver
}

// Decode a LabPBR 1.3 specular texel (as stored in colortex3) + albedo into a Material.
Material decodeMaterial(vec3 albedo, vec4 spec, int id) {
    Material m;
    m.albedo     = albedo;
    m.id         = id;
    m.smoothness = spec.r;
    m.roughness  = max(sqr(1.0 - spec.r), 0.002);
    int g = int(spec.g * 255.0 + 0.5);
    m.metal = g >= 230;
    if (g >= 230 && g <= 237)  m.f0 = labMetalF0(g - 230);
    else if (g > 237)          m.f0 = albedo;            // "albedo is F0" metal
    else                       m.f0 = vec3(max(spec.g, 0.02));  // dielectric, 0.02 minimum (≈ water/organic)
    int b = int(spec.b * 255.0 + 0.5);
    m.porosity = b <= 64 ? float(b) / 64.0 : 0.0;
    m.sss      = b >  64 ? float(b - 65) / 190.0 : 0.0;
    m.emission = spec.a < 1.0 ? spec.a * 255.0 / 254.0 : 0.0;
    if (id == MAT_FOLIAGE || id == MAT_LEAVES) m.sss = max(m.sss, id == MAT_LEAVES ? 0.7 : 0.5);
    return m;
}

// Plausible LabPBR values for vanilla blocks when no PBR pack is present (AUTO_PBR).
// Returns a LabPBR-encoded specular texel.
vec4 autoPBR(int blockId, vec3 albedo) {
    float lum = dot(albedo, vec3(0.333));
    if (blockId == BLOCK_METAL_IRON)   return vec4(0.78, 230.0 / 255.0, 0.0, 0.0);
    // Gold: "albedo is F0" so the texture (bevels, raw gold nuggets) and the saturated
    // yellow survive; the measured gold F0 is a flat pale beige that erased both.
    // Brushed, not mirror: smoothness follows the texture brightness.
    if (blockId == BLOCK_METAL_GOLD)   return vec4(0.45 + 0.3 * lum, 1.0, 0.0, 0.0);
    if (blockId == BLOCK_METAL_COPPER) return vec4(0.70, 234.0 / 255.0, 0.0, 0.0);
    if (blockId == BLOCK_POLISHED)     return vec4(0.55 + 0.2 * lum, 0.04, 0.0, 0.0);
    if (blockId == BLOCK_ICE)          return vec4(0.96, 0.02, 0.0, 0.0);
    if (blockId == BLOCK_GLASS || blockId == BLOCK_STAINED_GLASS) return vec4(0.98, 0.04, 0.0, 0.0);
    if (blockId == BLOCK_SNOW)         return vec4(0.25, 0.02, 120.0 / 255.0, 0.0);
    if (blockId == BLOCK_SAND)         return vec4(0.10, 0.02, 48.0 / 255.0, 0.0);
    if (isSSSBlock(blockId))           return vec4(0.30, 0.02, 200.0 / 255.0, 0.0);
    // generic: slightly glossy where bright, porous where dark — reads as "rough stone/wood"
    return vec4(0.12 + 0.18 * lum * lum, 0.02, 40.0 / 255.0, 0.0);
}

// Emission for vanilla light sources (luminance-keyed so only the bright parts glow).
float autoEmission(int blockId, vec3 albedo) {
    float lum = maxOf(albedo);
    if (blockId == BLOCK_LAVA || blockId == BLOCK_FIRE) return 1.0;
    if (blockId == BLOCK_MAGMA) return smoothstep(0.45, 0.8, lum) * 0.6;
    if (isEmissiveBlock(blockId)) return smoothstep(0.55, 0.95, lum);
    return 0.0;
}

#endif
