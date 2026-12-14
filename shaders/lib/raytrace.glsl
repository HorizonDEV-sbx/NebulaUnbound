// =====================================================================================
//  Screen-space ray tracing, shared by SSR and SSGI.
//  The ray is clipped to the near plane and the screen, then marched LINEARLY IN SCREEN
//  SPACE (NDC depth is affine in screen space, so comparisons are perspective-correct),
//  followed by a binary-search refinement around the first crossing.
// =====================================================================================
#ifndef RAYTRACE_GLSL
#define RAYTRACE_GLSL

// Remove the TAA jitter before reconstructing positions so G-buffer and rays agree.
vec2 unjitter(vec2 uv) { return uv - taaJitter() * 0.5; }

vec3 dhScreenToView(vec3 s) {
#ifdef DISTANT_HORIZONS
    return projectAndDivide(dhProjectionInverse, s * 2.0 - 1.0);
#else
    return screenToView(s);
#endif
}

// Opaque surface lookup with Distant Horizons fallback. Returns false for sky.
bool getOpaqueView(vec2 uv, out vec3 viewPos, out bool isDH) {
    isDH = false;
    float d = texture(depthtex1, uv).r;
    if (d < 1.0) { viewPos = screenToView(vec3(unjitter(uv), d)); return true; }
#ifdef DISTANT_HORIZONS
    float dd = texture(dhDepthTex1, uv).r;
    if (dd < 1.0) { viewPos = dhScreenToView(vec3(unjitter(uv), dd)); isDH = true; return true; }
#endif
    viewPos = screenToView(vec3(unjitter(uv), 1.0));
    return false;
}

// Same, but including translucents (water surface, glass).
bool getFullView(vec2 uv, out vec3 viewPos, out bool isDH) {
    isDH = false;
    float d = texture(depthtex0, uv).r;
    if (d < 1.0) { viewPos = screenToView(vec3(unjitter(uv), d)); return true; }
#ifdef DISTANT_HORIZONS
    float dd = texture(dhDepthTex0, uv).r;
    if (dd < 1.0) { viewPos = dhScreenToView(vec3(unjitter(uv), dd)); isDH = true; return true; }
#endif
    viewPos = screenToView(vec3(unjitter(uv), 1.0));
    return false;
}

// vo: view-space origin, vd: normalized view-space direction, maxDist: blocks.
// Returns true on hit; hitUV.xy = screen uv, hitUV.z = depth.
bool traceScreen(vec3 vo, vec3 vd, float maxDist, int steps, int refine, float dither, out vec3 hitUV) {
    hitUV = vec3(0.0);
    // Clip the ray against the near plane.
    float len = maxDist;
    if (vo.z + vd.z * len > -near) len = (-near - vo.z) / vd.z * 0.999;
    if (len <= 0.0) return false;

    vec3 so = viewToScreen(vo);
    vec3 se = viewToScreen(vo + vd * len);
    vec3 sd = se - so;

    // Clip against the screen borders.
    vec2 tBorder = mix((1.0 - so.xy) / sd.xy, -so.xy / sd.xy, step(sd.xy, vec2(0.0)));
    float tMax = min(1.0, min(sd.x != 0.0 ? tBorder.x : 1e9, sd.y != 0.0 ? tBorder.y : 1e9));
    sd *= max(tMax, 0.0);

    vec3 stepV = sd / float(steps);
    vec3 p = so + stepV * dither;
    float minThickness = 0.5;

    for (int i = 0; i < steps; i++, p += stepV) {
        if (p.z >= 1.0) break;
        float d = texelFetch(depthtex1, ivec2(p.xy * viewSize()), 0).r;
        if (d < MC_HAND_DEPTH) continue;
        if (p.z > d) {
            float rayZ = linearizeDepthExact(p.z), sceneZ = linearizeDepthExact(d);
            float thickness = max(minThickness, abs(linearizeDepthExact(p.z + stepV.z) - rayZ) * 2.0);
            if (rayZ - sceneZ > thickness) continue;   // passed behind a thin object
            // Binary refinement between previous and current step.
            vec3 a = p - stepV, b = p;
            for (int j = 0; j < refine; j++) {
                vec3 m = (a + b) * 0.5;
                float dm = texelFetch(depthtex1, ivec2(m.xy * viewSize()), 0).r;
                if (m.z > dm) b = m; else a = m;
            }
            hitUV = b;
            return d < 1.0;
        }
    }
    return false;
}

#endif
