// GGX microfacet BRDF + helpers. Light units: `E` is illuminance perpendicular to the light.
#ifndef BRDF_GLSL
#define BRDF_GLSL

vec3 fresnelSchlick(float cosT, vec3 f0) { return f0 + (1.0 - f0) * pow5(1.0 - cosT); }
vec3 fresnelSchlickRough(float cosT, vec3 f0, float a) {
    return f0 + (max(vec3(1.0 - a), f0) - f0) * pow5(1.0 - cosT);
}
float fresnelDielectric(float cosI, float eta) { // exact, used for water
    float s = 1.0 - eta * eta * (1.0 - cosI * cosI);
    if (s < 0.0) return 1.0;
    float cosT = sqrt(s);
    float rs = (eta * cosI - cosT) / (eta * cosI + cosT);
    float rp = (eta * cosT - cosI) / (eta * cosT + cosI);
    return 0.5 * (rs * rs + rp * rp);
}

float D_GGX(float NdotH, float a) {
    float a2 = a * a;
    float d = (NdotH * a2 - NdotH) * NdotH + 1.0;
    return a2 / (PI * d * d + 1e-7);
}
float V_SmithGGXCorrelated(float NdotV, float NdotL, float a) {
    float a2 = a * a;
    float gv = NdotL * sqrt(NdotV * NdotV * (1.0 - a2) + a2);
    float gl = NdotV * sqrt(NdotL * NdotL * (1.0 - a2) + a2);
    return 0.5 / (gv + gl + 1e-6);
}

// Direct lighting from one directional light. Returns radiance (multiply by light E outside).
vec3 directBRDF(vec3 n, vec3 v, vec3 l, Material m, out vec3 specOut) {
    vec3 h = normalize(v + l);
    float NdotL = saturate(dot(n, l));
    float NdotV = max(dot(n, v), 1e-4);
    float NdotH = saturate(dot(n, h));
    float VdotH = saturate(dot(v, h));
    vec3  F = fresnelSchlick(VdotH, m.f0);
    // Clamp roughness for analytic lights so the sun's finite size doesn't turn into a 1-pixel spike.
    float a = max(m.roughness, 0.02 * SUN_ANGULAR_SIZE);
    specOut = F * D_GGX(NdotH, a) * V_SmithGGXCorrelated(NdotV, NdotL, a) * NdotL;
    vec3 kd = m.metal ? vec3(0.0) : (1.0 - F);
    return kd * m.albedo / PI * NdotL;
}

// GGX VNDF importance sampling (Heitz 2018), view vector in tangent space.
vec3 sampleGGXVNDF(vec3 Ve, float a, vec2 u) {
    vec3 Vh = normalize(vec3(a * Ve.x, a * Ve.y, Ve.z));
    float lensq = Vh.x * Vh.x + Vh.y * Vh.y;
    vec3 T1 = lensq > 0.0 ? vec3(-Vh.y, Vh.x, 0.0) * inversesqrt(lensq) : vec3(1.0, 0.0, 0.0);
    vec3 T2 = cross(Vh, T1);
    float r = sqrt(u.x), phi = TAU * u.y;
    float t1 = r * cos(phi), t2 = r * sin(phi);
    float s = 0.5 * (1.0 + Vh.z);
    t2 = (1.0 - s) * sqrt(1.0 - t1 * t1) + s * t2;
    vec3 Nh = t1 * T1 + t2 * T2 + sqrt(max(0.0, 1.0 - t1 * t1 - t2 * t2)) * Vh;
    return normalize(vec3(a * Nh.x, a * Nh.y, max(0.0, Nh.z)));
}

mat3 tbnFromNormal(vec3 n) {
    vec3 t = normalize(cross(abs(n.y) < 0.999 ? vec3(0, 1, 0) : vec3(1, 0, 0), n));
    return mat3(t, cross(n, t), n);
}
vec3 cosineHemisphere(vec3 n, vec2 u) {
    float r = sqrt(u.x), phi = TAU * u.y;
    return tbnFromNormal(n) * vec3(r * cos(phi), r * sin(phi), sqrt(max(0.0, 1.0 - u.x)));
}

// Split-sum environment BRDF approximation (Karis mobile fit).
vec3 envBRDFApprox(vec3 f0, float NdotV, float a) {
    vec4 c0 = vec4(-1.0, -0.0275, -0.572, 0.022);
    vec4 c1 = vec4(1.0, 0.0425, 1.04, -0.04);
    vec4 r = sqrt(a) * c0 + c1;
    float a004 = min(r.x * r.x, exp2(-9.28 * NdotV)) * r.x + r.y;
    vec2 AB = vec2(-1.04, 1.04) * a004 + r.zw;
    return f0 * AB.x + AB.y;
}

#endif
