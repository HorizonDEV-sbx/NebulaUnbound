// Vanilla sky / sun / moon / clouds are replaced by the physical sky, so these draw nothing.
#ifdef VSH
void main() { gl_Position = vec4(-2.0, -2.0, -2.0, 1.0); }
#else
/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;
void main() { discard; }
#endif
