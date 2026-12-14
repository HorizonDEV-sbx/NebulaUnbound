// Additive emissive overlays (spider eyes, armor/item glint, beacon beam, damage overlay).
// Before `deferred5` these accumulate into colortex0, which deferred5 adds on top of lighting.
// After it (translucent phase) they land directly on the lit image. Same code either way.
#include "/lib/header.glsl"

#ifdef VSH
out vec2 texcoord;
out vec4 glcolor;
void main() {
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    glcolor = gl_Color;
    gl_Position = ftransform();
    gl_Position.xy += taaJitter() * gl_Position.w;
}
#else
uniform sampler2D gtexture;
in vec2 texcoord;
in vec4 glcolor;

#ifdef PROGRAM_DAMAGE
/* RENDERTARGETS: 1 */
#else
/* RENDERTARGETS: 0 */
#endif
layout(location = 0) out vec4 outColor;

void main() {
    vec4 c = texture(gtexture, texcoord) * glcolor;
#ifdef PROGRAM_DAMAGE
    outColor = c;                                    // multiplied into albedo by the vanilla blend
#else
    if (c.a < 0.01) discard;
    outColor = vec4(srgbToLinear(c.rgb) * EMISSION_STRENGTH, c.a);
#endif
}
#endif
