// =====================================================================================
//  prepare1: colored block light propagation (one step per frame) into colortex9.
//  Runs after the shadow pass, so this frame's voxel world (shadowcolor1) is ready.
//  Reads the previous volume (colortex9, shifted by the camera's block movement) and writes
//  the new one. Row 512 (auto exposure) is copied through untouched.
// =====================================================================================
#include "/lib/header.glsl"
#include "/lib/voxel.glsl"
#include "/lib/floodfill.glsl"

#ifdef VSH
flat out ivec3 shift;
void main() {
    gl_Position = ftransform();
    // Where last frame's volume origin is, relative to this frame's (whole blocks).
    shift = ivec3(floor(cameraPosition)) - ivec3(floor(previousCameraPosition));
}
#else
flat in ivec3 shift;

/* RENDERTARGETS: 9 */
layout(location = 0) out vec4 outLight;

const ivec3 DIRS[6] = ivec3[6](ivec3(1, 0, 0), ivec3(-1, 0, 0), ivec3(0, 1, 0), ivec3(0, -1, 0), ivec3(0, 0, 1), ivec3(0, 0, -1));

void main() {
    ivec2 px = ivec2(gl_FragCoord.xy);
    if (px.y >= 512) { outLight = texelFetch(colortex9, px, 0); return; }

    ivec3 f = floodCoord(px);
    Voxel vx = voxelFetch(f - FLOOD_HALF + VOXEL_HALF);
    vec3 L = vec3(0.0);
    if (vx.light > 0.0) {
        L = vx.color * vx.light;                       // light source
    } else if (!vx.solid) {
        vec3 sum = vec3(0.0), mx = vec3(0.0);
        for (int i = 0; i < 6; i++) {
            vec3 n = floodFetch(f + DIRS[i] + shift);  // previous frame, same world block
            sum += n; mx = max(mx, n);
        }
        // Mostly "brightest neighbour" (vanilla-like reach, no square artefacts thanks to the
        // averaged part), decaying ~15% per block.
        L = mix(sum / 6.0, mx, 0.6) * 0.92;
        L *= step(0.002, maxOf(L));                    // let darkness settle to exactly 0
    }
    outLight = vec4(L, 1.0);
}
#endif
