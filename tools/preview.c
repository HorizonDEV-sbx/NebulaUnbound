// Offline preview of the sky + sun using the pack's REAL shaders (macOS OpenGL 4.1 core).
// Runs: prepare (sky LUT) -> preview scene (sky + sun disc) -> final (glare, starburst, bloom, AgX, grade).
// Usage: preview prep.vsh prep.fsh scene.vsh scene.fsh final.vsh final.fsh out.ppm sunElev sunAz camPitch fov W H
#include <OpenGL/OpenGL.h>
#include <OpenGL/gl3.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static char* readFile(const char* p) {
    FILE* f = fopen(p, "rb"); if (!f) { fprintf(stderr, "missing %s\n", p); exit(1); }
    fseek(f, 0, SEEK_END); long n = ftell(f); rewind(f);
    char* s = malloc(n + 1); fread(s, 1, n, f); s[n] = 0; fclose(f); return s;
}
static GLuint compile(GLenum t, const char* path) {
    char* src = readFile(path); GLuint s = glCreateShader(t);
    const char* p = src; glShaderSource(s, 1, &p, NULL); glCompileShader(s);
    GLint ok; glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
    if (!ok) { char log[8192]; glGetShaderInfoLog(s, 8192, NULL, log); fprintf(stderr, "%s\n%s\n", path, log); exit(1); }
    return s;
}
static GLuint program(const char* v, const char* f) {
    GLuint p = glCreateProgram();
    glAttachShader(p, compile(GL_VERTEX_SHADER, v)); glAttachShader(p, compile(GL_FRAGMENT_SHADER, f));
    glBindAttribLocation(p, 0, "nu_Vertex"); glBindAttribLocation(p, 1, "nu_MultiTexCoord0");
    glLinkProgram(p);
    GLint ok; glGetProgramiv(p, GL_LINK_STATUS, &ok);
    if (!ok) { char log[4096]; glGetProgramInfoLog(p, 4096, NULL, log); fprintf(stderr, "link %s\n%s\n", v, log); exit(1); }
    return p;
}
static GLuint tex(int w, int h, GLenum ifmt, GLenum fmt, GLenum type, const void* data, int mips) {
    GLuint t; glGenTextures(1, &t); glBindTexture(GL_TEXTURE_2D, t);
    glTexImage2D(GL_TEXTURE_2D, 0, ifmt, w, h, 0, fmt, type, data);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, mips ? GL_LINEAR_MIPMAP_LINEAR : GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    return t;
}
static void mul(const float* a, const float* b, float* o) { // column-major 4x4
    for (int c = 0; c < 4; c++) for (int r = 0; r < 4; r++) {
        float s = 0; for (int k = 0; k < 4; k++) s += a[k * 4 + r] * b[c * 4 + k]; o[c * 4 + r] = s; }
}
static void invert(const float* m, float* inv) { // general 4x4 inverse (MESA)
    float t[16];
    t[0] = m[5]*m[10]*m[15]-m[5]*m[11]*m[14]-m[9]*m[6]*m[15]+m[9]*m[7]*m[14]+m[13]*m[6]*m[11]-m[13]*m[7]*m[10];
    t[4] = -m[4]*m[10]*m[15]+m[4]*m[11]*m[14]+m[8]*m[6]*m[15]-m[8]*m[7]*m[14]-m[12]*m[6]*m[11]+m[12]*m[7]*m[10];
    t[8] = m[4]*m[9]*m[15]-m[4]*m[11]*m[13]-m[8]*m[5]*m[15]+m[8]*m[7]*m[13]+m[12]*m[5]*m[11]-m[12]*m[7]*m[9];
    t[12] = -m[4]*m[9]*m[14]+m[4]*m[10]*m[13]+m[8]*m[5]*m[14]-m[8]*m[6]*m[13]-m[12]*m[5]*m[10]+m[12]*m[6]*m[9];
    t[1] = -m[1]*m[10]*m[15]+m[1]*m[11]*m[14]+m[9]*m[2]*m[15]-m[9]*m[3]*m[14]-m[13]*m[2]*m[11]+m[13]*m[3]*m[10];
    t[5] = m[0]*m[10]*m[15]-m[0]*m[11]*m[14]-m[8]*m[2]*m[15]+m[8]*m[3]*m[14]+m[12]*m[2]*m[11]-m[12]*m[3]*m[10];
    t[9] = -m[0]*m[9]*m[15]+m[0]*m[11]*m[13]+m[8]*m[1]*m[15]-m[8]*m[3]*m[13]-m[12]*m[1]*m[11]+m[12]*m[3]*m[9];
    t[13] = m[0]*m[9]*m[14]-m[0]*m[10]*m[13]-m[8]*m[1]*m[14]+m[8]*m[2]*m[13]+m[12]*m[1]*m[10]-m[12]*m[2]*m[9];
    t[2] = m[1]*m[6]*m[15]-m[1]*m[7]*m[14]-m[5]*m[2]*m[15]+m[5]*m[3]*m[14]+m[13]*m[2]*m[7]-m[13]*m[3]*m[6];
    t[6] = -m[0]*m[6]*m[15]+m[0]*m[7]*m[14]+m[4]*m[2]*m[15]-m[4]*m[3]*m[14]-m[12]*m[2]*m[7]+m[12]*m[3]*m[6];
    t[10] = m[0]*m[5]*m[15]-m[0]*m[7]*m[13]-m[4]*m[1]*m[15]+m[4]*m[3]*m[13]+m[12]*m[1]*m[7]-m[12]*m[3]*m[5];
    t[14] = -m[0]*m[5]*m[14]+m[0]*m[6]*m[13]+m[4]*m[1]*m[14]-m[4]*m[2]*m[13]-m[12]*m[1]*m[6]+m[12]*m[2]*m[5];
    t[3] = -m[1]*m[6]*m[11]+m[1]*m[7]*m[10]+m[5]*m[2]*m[11]-m[5]*m[3]*m[10]-m[9]*m[2]*m[7]+m[9]*m[3]*m[6];
    t[7] = m[0]*m[6]*m[11]-m[0]*m[7]*m[10]-m[4]*m[2]*m[11]+m[4]*m[3]*m[10]+m[8]*m[2]*m[7]-m[8]*m[3]*m[6];
    t[11] = -m[0]*m[5]*m[11]+m[0]*m[7]*m[9]+m[4]*m[1]*m[11]-m[4]*m[3]*m[9]-m[8]*m[1]*m[7]+m[8]*m[3]*m[5];
    t[15] = m[0]*m[5]*m[10]-m[0]*m[6]*m[9]-m[4]*m[1]*m[10]+m[4]*m[2]*m[9]+m[8]*m[1]*m[6]-m[8]*m[2]*m[5];
    float det = m[0]*t[0]+m[1]*t[4]+m[2]*t[8]+m[3]*t[12];
    for (int i = 0; i < 16; i++) inv[i] = t[i] / det;
}

static float MV[16], MVI[16], P[16], PI_[16], ORTHO[16], ID[16];
static float sunView[3], W, H;
static float sunAngleU;

static void setCommon(GLuint p) {
    glUseProgram(p);
#define U1F(n, v) { GLint l = glGetUniformLocation(p, n); if (l >= 0) glUniform1f(l, v); }
#define U1I(n, v) { GLint l = glGetUniformLocation(p, n); if (l >= 0) glUniform1i(l, v); }
#define UM4(n, m) { GLint l = glGetUniformLocation(p, n); if (l >= 0) glUniformMatrix4fv(l, 1, GL_FALSE, m); }
#define U3F(n, x, y, z) { GLint l = glGetUniformLocation(p, n); if (l >= 0) glUniform3f(l, x, y, z); }
    U1F("viewWidth", W); U1F("viewHeight", H); U1F("aspectRatio", W / H);
    U1F("near", 0.05f); U1F("far", 256.0f); U1F("sunAngle", sunAngleU); U1F("frameTime", 1.0f / 60.0f);
    U1I("frameCounter", 0); U1I("moonPhase", 0); U1I("worldDay", 3); U1F("frameTimeCounter", 37.0f);
    U1I("noisetex", 16);
    U3F("cameraPosition", 0, 100, 0);
    UM4("gbufferModelView", MV); UM4("gbufferModelViewInverse", MVI);
    UM4("gbufferProjection", P); UM4("gbufferProjectionInverse", PI_);
    U3F("sunPosition", sunView[0] * 100, sunView[1] * 100, sunView[2] * 100);
    U3F("moonPosition", -sunView[0] * 100, -sunView[1] * 100, -sunView[2] * 100);
    U3F("shadowLightPosition", sunView[0] * 100, sunView[1] * 100, sunView[2] * 100);
    U3F("upPosition", MV[4] * 100, MV[5] * 100, MV[6] * 100);
    UM4("nu_ModelViewMatrix", ID); UM4("nu_ProjectionMatrix", ORTHO); UM4("nu_TextureMatrix[0]", ID);
    char name[32];
    for (int i = 0; i < 15; i++) { snprintf(name, 32, "colortex%d", i); U1I(name, i); }
    U1I("depthtex0", 15);
}

int main(int argc, char** argv) {
    if (argc < 14) { fprintf(stderr, "usage\n"); return 1; }
    float el = atof(argv[8]) * M_PI / 180, az = atof(argv[9]) * M_PI / 180;
    float pitch = atof(argv[10]) * M_PI / 180, fov = atof(argv[11]) * M_PI / 180;
    W = atof(argv[12]); H = atof(argv[13]);
    sunAngleU = el >= 0 ? 0.1f : 0.6f;

    CGLPixelFormatAttribute a[] = { kCGLPFAOpenGLProfile, (CGLPixelFormatAttribute)kCGLOGLPVersion_GL4_Core, kCGLPFAAccelerated, 0 };
    CGLPixelFormatObj pf; GLint n; CGLChoosePixelFormat(a, &pf, &n);
    CGLContextObj ctx; CGLCreateContext(pf, NULL, &ctx); CGLSetCurrentContext(ctx);

    // Camera: looks toward the sun's azimuth with the given pitch. Sun in player space.
    float sd[3] = { cosf(el) * cosf(az), sinf(el), cosf(el) * sinf(az) };
    float f[3] = { cosf(pitch) * cosf(az), sinf(pitch), cosf(pitch) * sinf(az) };
    float r[3] = { f[1] * 0 - f[2] * 1, f[2] * 0 - f[0] * 0, f[0] * 1 - f[1] * 0 };   // cross(f, up)
    float rl = sqrtf(r[0] * r[0] + r[1] * r[1] + r[2] * r[2]); for (int i = 0; i < 3; i++) r[i] /= rl;
    float u[3] = { r[1] * f[2] - r[2] * f[1], r[2] * f[0] - r[0] * f[2], r[0] * f[1] - r[1] * f[0] };
    memset(MV, 0, sizeof MV);
    MV[0] = r[0]; MV[4] = r[1]; MV[8] = r[2];
    MV[1] = u[0]; MV[5] = u[1]; MV[9] = u[2];
    MV[2] = -f[0]; MV[6] = -f[1]; MV[10] = -f[2]; MV[15] = 1;
    invert(MV, MVI);
    for (int i = 0; i < 3; i++) sunView[i] = MV[i] * sd[0] + MV[4 + i] * sd[1] + MV[8 + i] * sd[2];
    float fy = 1.0f / tanf(fov / 2), N = 0.05f, F = 256.0f;
    memset(P, 0, sizeof P); P[0] = fy / (W / H); P[5] = fy; P[10] = (F + N) / (N - F); P[11] = -1; P[14] = 2 * F * N / (N - F);
    invert(P, PI_);
    memset(ID, 0, sizeof ID); ID[0] = ID[5] = ID[10] = ID[15] = 1;
    memset(ORTHO, 0, sizeof ORTHO); ORTHO[0] = 2; ORTHO[5] = 2; ORTHO[10] = -1; ORTHO[12] = -1; ORTHO[13] = -1; ORTHO[15] = 1;

    GLuint progPrep = program(argv[1], argv[2]), progScene = program(argv[3], argv[4]), progFinal = program(argv[5], argv[6]);

    float quad[] = { 0,0,0,1, 0,0,0,1,  1,0,0,1, 1,0,0,1,  1,1,0,1, 1,1,0,1,  0,0,0,1, 0,0,0,1,  1,1,0,1, 1,1,0,1,  0,1,0,1, 0,1,0,1 };
    GLuint vao, vbo; glGenVertexArrays(1, &vao); glBindVertexArray(vao);
    glGenBuffers(1, &vbo); glBindBuffer(GL_ARRAY_BUFFER, vbo); glBufferData(GL_ARRAY_BUFFER, sizeof quad, quad, GL_STATIC_DRAW);
    glEnableVertexAttribArray(0); glVertexAttribPointer(0, 4, GL_FLOAT, GL_FALSE, 32, (void*)0);
    glEnableVertexAttribArray(1); glVertexAttribPointer(1, 4, GL_FLOAT, GL_FALSE, 32, (void*)16);

    // Iris-like noisetex: 256x256 random values, bilinear, repeat.
    unsigned char* nz = malloc(256 * 256 * 4); srand(7); for (int i = 0; i < 256 * 256 * 4; i++) nz[i] = rand() & 255;
    GLuint tnoise; glGenTextures(1, &tnoise); glActiveTexture(GL_TEXTURE16); glBindTexture(GL_TEXTURE_2D, tnoise);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, 256, 256, 0, GL_RGBA, GL_UNSIGNED_BYTE, nz);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR); glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_REPEAT); glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_REPEAT);
    glActiveTexture(GL_TEXTURE0);
    float one[4] = { 1, 1, 1, 1 };
    GLuint t4 = tex(256, 256, GL_RGBA16F, GL_RGBA, GL_FLOAT, NULL, 0);
    GLuint t0 = tex(W, H, GL_RGBA16F, GL_RGBA, GL_FLOAT, NULL, 1), t8 = tex(1, 1, GL_RGBA32F, GL_RGBA, GL_FLOAT, one, 0);
    GLuint tdepth = tex(1, 1, GL_RGBA32F, GL_RGBA, GL_FLOAT, one, 0), tout = tex(W, H, GL_RGBA8, GL_RGBA, GL_UNSIGNED_BYTE, NULL, 0);
    GLuint fbo; glGenFramebuffers(1, &fbo); glBindFramebuffer(GL_FRAMEBUFFER, fbo);

    // 1. prepare -> colortex4 (sky LUT rows 0-126, globals row 127, Mie rows 128-254)
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, t4, 0);
    GLenum oneB[1] = { GL_COLOR_ATTACHMENT0 }; glDrawBuffers(1, oneB);
    glViewport(0, 0, 256, 256); setCommon(progPrep); glDrawArrays(GL_TRIANGLES, 0, 6);

    // 2. scene -> colortex0
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, t0, 0);
    glViewport(0, 0, W, H);
    glActiveTexture(GL_TEXTURE4); glBindTexture(GL_TEXTURE_2D, t4);
    setCommon(progScene); glDrawArrays(GL_TRIANGLES, 0, 6);
    glBindTexture(GL_TEXTURE_2D, 0);
    glActiveTexture(GL_TEXTURE0); glBindTexture(GL_TEXTURE_2D, t0); glGenerateMipmap(GL_TEXTURE_2D);

    // 3. auto exposure, same metering as composite6 (on the HDR scene, CPU side)
    float* hdr = malloc(W * H * 16); glGetTexImage(GL_TEXTURE_2D, 0, GL_RGBA, GL_FLOAT, hdr);
    double sl = 0, sw = 0;
    for (int y = 0; y < 9; y++) for (int x = 0; x < 16; x++) {
        int px = (int)((x + 0.5) / 16 * W), py = (int)((y + 0.5) / 9 * H);
        float* c = hdr + (py * (int)W + px) * 4;
        float l = 0.2126f * c[0] + 0.7152f * c[1] + 0.0722f * c[2];
        float dx = (x + 0.5f) / 16 - 0.5f, dy = (y + 0.5f) / 9 - 0.5f, w = expf(-(dx * dx + dy * dy) * 4);
        sl += log2f(fmaxf(l, 1e-5f)) * w; sw += w;
    }
    float avg = exp2f(sl / sw);
    float key = 0.18f * (0.25f + 0.75f * fminf(fmaxf((avg - 0.0005f) / 0.0495f, 0), 1));
    float expo[4] = { fminf(fmaxf(key / avg, 0.03f), 25.0f), 0, 0, 1 };
    if (getenv("PREVIEW_EXPOSURE")) expo[0] = atof(getenv("PREVIEW_EXPOSURE"));   // e.g. the exposure lit terrain would give
    // colortex9 = 512x513: light volume (zero here) + exposure texel at (0, 512)
    float* v9 = calloc(512 * 513 * 4, sizeof(float)); memcpy(v9 + 512 * 512 * 4, expo, sizeof expo);
    GLuint t9 = tex(512, 513, GL_RGBA32F, GL_RGBA, GL_FLOAT, v9, 0);
    fprintf(stderr, "avg scene luminance %.4f  exposure %.3f\n", avg, expo[0]);

    // 4. final -> RGBA8
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, tout, 0);
    glActiveTexture(GL_TEXTURE0); glBindTexture(GL_TEXTURE_2D, t0);
    glActiveTexture(GL_TEXTURE4); glBindTexture(GL_TEXTURE_2D, t4);
    glActiveTexture(GL_TEXTURE8); glBindTexture(GL_TEXTURE_2D, t8);
    glActiveTexture(GL_TEXTURE9); glBindTexture(GL_TEXTURE_2D, t9);
    glActiveTexture(GL_TEXTURE15); glBindTexture(GL_TEXTURE_2D, tdepth);
    setCommon(progFinal); glDrawArrays(GL_TRIANGLES, 0, 6);

    unsigned char* px = malloc(W * H * 4); glReadPixels(0, 0, W, H, GL_RGBA, GL_UNSIGNED_BYTE, px);
    FILE* o = fopen(argv[7], "wb"); fprintf(o, "P6\n%d %d\n255\n", (int)W, (int)H);
    for (int y = H - 1; y >= 0; y--) for (int x = 0; x < W; x++) fwrite(px + (y * (int)W + x) * 4, 1, 3, o);
    fclose(o);
    GLenum err = glGetError(); if (err) fprintf(stderr, "GL error 0x%x\n", err);
    return 0;
}
