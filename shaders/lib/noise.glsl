// Texture-based value noise built on Iris' noisetex (256², linear filtered).
#ifndef NOISE_GLSL
#define NOISE_GLSL

const int noiseTextureResolution = 256;

float noise2D(vec2 p) { return textureLod(noisetex, (p + 0.5) / 256.0, 0.0).r; }

// 3D value noise from two 2D lookups (z slices offset by a prime vector).
float noise3D(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    vec2 uv = i.xy + vec2(37.0, 17.0) * i.z + f.xy;
    float a = textureLod(noisetex, (uv + 0.5) / 256.0, 0.0).r;
    float b = textureLod(noisetex, (uv + vec2(37.0, 17.0) + 0.5) / 256.0, 0.0).r;
    return mix(a, b, f.z);
}

#endif
