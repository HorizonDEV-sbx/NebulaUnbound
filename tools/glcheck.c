// Compile GLSL files with the macOS OpenGL 4.1 core driver. Usage: glcheck vert|geom|frag file...
#include <OpenGL/OpenGL.h>
#include <OpenGL/gl3.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
int main(int argc, char** argv) {
    CGLPixelFormatAttribute a[] = { kCGLPFAOpenGLProfile, (CGLPixelFormatAttribute)kCGLOGLPVersion_GL4_Core, kCGLPFAAccelerated, 0 };
    CGLPixelFormatObj pf; GLint n; CGLChoosePixelFormat(a, &pf, &n);
    CGLContextObj ctx; CGLCreateContext(pf, NULL, &ctx); CGLSetCurrentContext(ctx);
    int fails = 0;
    for (int i = 2; i < argc; i++) {
        FILE* f = fopen(argv[i], "rb"); fseek(f, 0, SEEK_END); long len = ftell(f); rewind(f);
        char* src = malloc(len + 1); fread(src, 1, len, f); src[len] = 0; fclose(f);
        GLuint s = glCreateShader(strcmp(argv[1], "vert") == 0 ? GL_VERTEX_SHADER : strcmp(argv[1], "geom") == 0 ? GL_GEOMETRY_SHADER : GL_FRAGMENT_SHADER);
        const char* p = src; glShaderSource(s, 1, &p, NULL); glCompileShader(s);
        GLint ok; glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
        if (!ok) { char log[8192]; glGetShaderInfoLog(s, 8192, NULL, log); printf("FAIL %s\n%s\n", argv[i], log); fails++; }
    }
    printf("%d failures\n", fails);
    return fails != 0;
}
