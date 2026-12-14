// =====================================================================================
//  ReSTIR GI reservoirs (Ouyang et al., "ReSTIR GI", HPG 2021), diffuse only.
//
//  A reservoir keeps ONE sample (the point the light comes from + its radiance) chosen among
//  everything it has seen with probability proportional to the target function
//      p̂(x) = luminance(L) * cos(n, x - p)
//  plus wsum (sum of resampling weights), M (number of candidates seen) and the unbiased
//  contribution weight W = wsum / (M * p̂(chosen)). The diffuse estimate is then
//      E/π = L * cos * W / π
//  which for a single cosine-sampled candidate reduces to plain L (same as the 1 spp tracer).
//
//  Storage: colortex14 = (position relative to the camera, W), colortex15 = (L, M).
// =====================================================================================
#ifndef RESTIR_GLSL
#define RESTIR_GLSL

struct Reservoir {
    vec3  pos;
    vec3  L;
    float wsum;
    float M;
    float W;
};

Reservoir reservoirInit() { return Reservoir(vec3(0.0), vec3(0.0), 0.0, 0.0, 0.0); }

float restirTarget(vec3 L, vec3 x, vec3 p, vec3 n) {
    vec3 d = x - p;
    float len = length(d);
    if (len < 1e-4) return 0.0;
    return luminance(L) * max(dot(n, d / len), 0.0);
}

// Stream one candidate (or a whole reservoir worth M candidates, with weight w) in.
void reservoirUpdate(inout Reservoir r, vec3 pos, vec3 L, float w, float M, float rnd) {
    r.wsum += w;
    r.M += M;
    if (w > 0.0 && rnd * r.wsum < w) { r.pos = pos; r.L = L; }
}

void reservoirFinalize(inout Reservoir r, vec3 p, vec3 n) {
    float t = restirTarget(r.L, r.pos, p, n);
    r.W = (t > 0.0 && r.M > 0.0) ? r.wsum / (r.M * t) : 0.0;
}

float restirRand(vec2 fragCoord, int salt) {
    float f = float(frameCounter % 1024);
    return hash12(fragCoord + vec2(f * 1.6180339 + float(salt) * 7.31, f * 0.7548777 + float(salt) * 3.17));
}

#endif
