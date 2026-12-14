// Link programs with the macOS OpenGL 4.1 core driver.
// Usage: gllink prog.vsh prog.fsh [prog.gsh] ...  (a .gsh right after its .fsh joins that program)
#include <OpenGL/OpenGL.h>
#include <OpenGL/gl3.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static GLuint sh(GLenum t, const char* path){ FILE* f=fopen(path,"rb"); fseek(f,0,SEEK_END); long n=ftell(f); rewind(f);
 char* s=malloc(n+1); fread(s,1,n,f); s[n]=0; fclose(f); GLuint o=glCreateShader(t); const char* p=s; glShaderSource(o,1,&p,NULL); glCompileShader(o); return o; }
static int ends(const char* s, const char* e){ size_t a=strlen(s), b=strlen(e); return a>=b && strcmp(s+a-b,e)==0; }
int main(int argc,char**argv){
 CGLPixelFormatAttribute a[]={kCGLPFAOpenGLProfile,(CGLPixelFormatAttribute)kCGLOGLPVersion_GL4_Core,kCGLPFAAccelerated,0};
 CGLPixelFormatObj pf; GLint n; CGLChoosePixelFormat(a,&pf,&n); CGLContextObj c; CGLCreateContext(pf,NULL,&c); CGLSetCurrentContext(c);
 int fails=0;
 for(int i=1;i+1<argc;){ GLuint p=glCreateProgram(); const char* name=argv[i];
  glAttachShader(p,sh(GL_VERTEX_SHADER,argv[i])); glAttachShader(p,sh(GL_FRAGMENT_SHADER,argv[i+1])); i+=2;
  if(i<argc && ends(argv[i],".gsh")){ glAttachShader(p,sh(GL_GEOMETRY_SHADER,argv[i])); i++; }
  glLinkProgram(p); GLint ok; glGetProgramiv(p,GL_LINK_STATUS,&ok);
  if(!ok){ char log[4096]; glGetProgramInfoLog(p,4096,NULL,log); printf("LINK FAIL %s\n%s\n",name,log); fails++; } }
 printf("%d link failures\n",fails); return fails!=0; }
