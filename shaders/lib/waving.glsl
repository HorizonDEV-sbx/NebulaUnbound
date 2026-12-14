// Wind animation for foliage. Used by gbuffers_terrain AND shadow so shadows move with plants.
#ifndef WAVING_GLSL
#define WAVING_GLSL

vec3 windOffset(vec3 worldPos, int blockId, bool topVertex) {
#ifdef WAVING_PLANTS
    float t = frameTimeCounter * WAVING_SPEED;
    float strength = 1.0 + rainStrength * 1.5;
    vec3 off = vec3(0.0);
    float gust = sin(t * 0.7 + worldPos.x * 0.05 + worldPos.z * 0.03) * 0.5 + 0.5;
    if (blockId == BLOCK_LEAVES) {
        off.x = sin(t * 1.7 + worldPos.x * 1.3 + worldPos.y) * 0.025;
        off.z = cos(t * 1.3 + worldPos.z * 1.1 + worldPos.y) * 0.025;
        off.y = sin(t * 2.1 + worldPos.x + worldPos.z) * 0.012;
        return off * strength * (0.6 + gust);
    }
    bool moves = (blockId == BLOCK_PLANT || blockId == BLOCK_TALL_LOWER) ? topVertex : (blockId == BLOCK_TALL_UPPER);
    if (!moves) return vec3(0.0);
    float amp = blockId == BLOCK_TALL_UPPER && topVertex ? 0.16 : 0.09;
    off.x = sin(t * 2.0 + worldPos.x * 0.9 + worldPos.z * 0.4) * amp;
    off.z = sin(t * 1.6 + worldPos.z * 0.8 + 1.7) * amp * 0.6;
    return off * strength * (0.4 + gust);
#else
    return vec3(0.0);
#endif
}

#endif
