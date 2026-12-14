# Inline includes, shim compatibility-profile builtins, compile every program in several option variants.
import re, os, sys, subprocess, glob
ROOT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','shaders'); S=os.path.join(os.path.dirname(os.path.abspath(__file__)),'build')
BUILTINS=['Vertex','Normal','Color','MultiTexCoord0','MultiTexCoord1','MultiTexCoord2','ModelViewMatrix','ProjectionMatrix','NormalMatrix','TextureMatrix']
def settings_variant(src, off=(), vals={}, on=()):
    for o in off: src=re.sub(r'^#define %s\b'%o, '//#define %s'%o, src, flags=re.M)
    for o in on: src=re.sub(r'^//#define %s\b'%o, '#define %s'%o, src, flags=re.M)
    for k,v in vals.items(): src=re.sub(r'^(#define %s )\S+'%k, r'\g<1>%s'%v, src, flags=re.M)
    return src
def inline(path, variant, seen):
    out=[]
    for line in open(path).read().split('\n'):
        m=re.match(r'\s*#include\s+"(/[^"]+)"',line)
        if m:
            p=ROOT+m.group(1)
            if p in seen: continue
            seen.add(p)
            if p.endswith('settings.glsl'): out.append(settings_variant(open(p).read(),**{k:x for k,x in variant.items() if k!='defs'}))
            else: out.append(inline(p,variant,seen))
        else: out.append(line)
    return '\n'.join(out)
def build(f, variant, dh):
    vert=f.endswith('.vsh')
    geom=f.endswith('.gsh')
    src=inline(f,variant,set())
    for b in BUILTINS: src=re.sub(r'\bgl_%s\b'%b,'nu_'+b,src)
    shim='#define DISTANT_HORIZONS\n#define DISTANT_HORIZONS_TEXTURES\n' if dh else ''
    shim+=''.join('#define %s\n'%d for d in variant.get('defs',[]))
    # Iris-provided macros: exercised in the dh=1 builds, absent (fallback paths) in dh=0.
    if dh: shim+='#define MC_RENDER_STAGE_TERRAIN_TRANSLUCENT 17\n#define IRIS_FEATURE_BLOCK_EMISSION_ATTRIBUTE\n'
    if vert:
        shim+='in vec4 nu_Vertex; in vec3 nu_Normal; in vec4 nu_Color; in vec4 nu_MultiTexCoord0, nu_MultiTexCoord1, nu_MultiTexCoord2;\n'
        shim+='uniform mat4 nu_ModelViewMatrix, nu_ProjectionMatrix; uniform mat3 nu_NormalMatrix; uniform mat4 nu_TextureMatrix[3];\n'
        shim+='#define ftransform() (nu_ProjectionMatrix * nu_ModelViewMatrix * nu_Vertex)\n'
        if os.path.basename(f).startswith('dh_'): shim+='in int dhMaterialId;\n'
    elif geom: pass
    elif dh and os.path.basename(f).startswith('dh_'):
        shim+='bool dh_hasTexture(){return true;} vec4 dh_sampleTexture(){return vec4(1.0);}\n'
    src=src.replace('#version 330 compatibility','#version 410 core\n'+shim,1)
    return src
variants={
 'default':dict(),
 'performance':dict(off=['VOXEL_PATH_TRACING','COLORED_BLOCKLIGHT','GI_ENABLED','POM_ENABLED','SSR_ROUGH_REFLECTIONS','CONTACT_SHADOWS','MOTION_BLUR','TAA_ENABLED','COLORED_SHADOWS','SSR_ENABLED','VOLUMETRIC_CLOUDS','AUTO_EXPOSURE','BLOOM_ENABLED','GI_DENOISE','WAVING_PLANTS','RAIN_PUDDLES','NORMAL_MAPPING','SPECULAR_MAPPING','AUTO_PBR','WATER_CAUSTICS','BORDER_FOG']),
 'extreme':dict(on=['DOF_ENABLED','CHROMATIC_ABERRATION'],vals={'GI_RAYS':'4','TONEMAP':'1','DEBUG_VIEW':'3','CINEMATIC_BARS':'1'}),
 'debug6':dict(vals={'DEBUG_VIEW':'6','TONEMAP':'2'}),
 'ssgi':dict(off=['VOXEL_PATH_TRACING'],vals={'RESTIR_SPATIAL_SAMPLES':'0'}),
 'lightonly':dict(off=['VOXEL_PATH_TRACING','GI_ENABLED']),
 'end':dict(defs=['DIM_END']),
 'noaurora':dict(off=['AURORA','END_SATURN']),
}
fails=0
os.makedirs(S+'/out',exist_ok=True)
for vname,v in variants.items():
  for dh in (False,True):
    files={'vert':[],'frag':[],'geom':[]}
    for f in sorted(glob.glob(ROOT+'/*.vsh')+glob.glob(ROOT+'/*.fsh')+glob.glob(ROOT+'/*.gsh')):
        o=f'{S}/out/{vname}_{int(dh)}_{os.path.basename(f)}'
        open(o,'w').write(build(f,v,dh))
        files['vert' if f.endswith('.vsh') else 'geom' if f.endswith('.gsh') else 'frag'].append(o)
    for k,fs in files.items():
        if not fs: continue
        r=subprocess.run([os.path.join(os.path.dirname(os.path.abspath(__file__)),'build','glcheck'),k]+fs,capture_output=True,text=True)
        if r.returncode: fails+=1; print(f'== {vname} dh={dh} {k}'); print(r.stdout[-6000:])
print('variant groups failing:',fails)

# Lint: a minus sign directly before an option macro becomes "--" after Iris' textual
# expansion when the option value is negative (e.g. -GRADE_TEMPERATURE -> --0.25). Require -(X).
opts=set(re.findall(r'^(?://)?#define (\w+) -?[\d.]+',open(ROOT+'/lib/settings.glsl').read(),re.M))
lint=0
for f in glob.glob(ROOT+'/program/*.glsl')+glob.glob(ROOT+'/lib/*.glsl'):
    for i,line in enumerate(open(f),1):
        for m in re.finditer(r'-([A-Z][A-Z0-9_]+)\b',line):
            if m.group(1) in opts: lint+=1; print(f'LINT {os.path.basename(f)}:{i}: write -({m.group(1)}) instead of -{m.group(1)}')
print('lint issues:',lint)
if fails or lint: sys.exit(1)
