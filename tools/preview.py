# Render a sky/sun preview PNG with the pack's real shaders (macOS).
#   python3 tools/preview.py <name> <sunElevDeg> <camPitchDeg> [fovDeg] [width] [height] [camAzimuthOffsetDeg]
#   Names starting with 'end' render The End (DIM_END).
# Output: tools/build/preview_<name>.png
import os, re, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, '..', 'shaders')
BUILD = os.path.join(HERE, 'build')
BUILTINS = ['Vertex', 'Normal', 'Color', 'MultiTexCoord0', 'MultiTexCoord1', 'MultiTexCoord2',
            'ModelViewMatrix', 'ProjectionMatrix', 'NormalMatrix', 'TextureMatrix']

def inline(path, seen):
    out = []
    for line in open(path).read().split('\n'):
        m = re.match(r'\s*#include\s+"(/[^"]+)"', line)
        if m:
            p = os.path.normpath(ROOT + m.group(1))
            if p not in seen:
                seen.add(p); out.append(inline(p, seen))
        else:
            out.append(line)
    return '\n'.join(out)

def emit(body, stage, dst, extra=''):
    src = '#version 330 compatibility\n#define %s\n%s%s' % (stage, extra, inline(body, set()))
    for b in BUILTINS: src = re.sub(r'\bgl_%s\b' % b, 'nu_' + b, src)
    shim = ''
    if stage == 'VSH':
        shim = ('in vec4 nu_Vertex; in vec3 nu_Normal; in vec4 nu_Color; in vec4 nu_MultiTexCoord0, nu_MultiTexCoord1, nu_MultiTexCoord2;\n'
                'uniform mat4 nu_ModelViewMatrix, nu_ProjectionMatrix; uniform mat3 nu_NormalMatrix; uniform mat4 nu_TextureMatrix[3];\n'
                '#define ftransform() (nu_ProjectionMatrix * nu_ModelViewMatrix * nu_Vertex)\n')
    src = src.replace('#version 330 compatibility', '#version 410 core\n' + shim, 1)
    open(dst, 'w').write(src)

def main():
    name, el, pitch = sys.argv[1], sys.argv[2], sys.argv[3]
    fov = sys.argv[4] if len(sys.argv) > 4 else '70'
    w = sys.argv[5] if len(sys.argv) > 5 else '960'
    h = sys.argv[6] if len(sys.argv) > 6 else '600'
    os.makedirs(BUILD, exist_ok=True)
    progs = [('prepare', os.path.join(ROOT, 'program/prepare.glsl')),
             ('scene', os.path.join(HERE, 'preview_scene.glsl')),
             ('final', os.path.join(ROOT, 'program/final.glsl'))]
    files = []
    for n, body in progs:
        for st, ext in (('VSH', 'vsh'), ('FSH', 'fsh')):
            dst = os.path.join(BUILD, 'pv_%s.%s' % (n, ext)); emit(body, st, dst, '#define DIM_END\n' if name.startswith('end') else ''); files.append(dst)
    exe = os.path.join(BUILD, 'preview')
    if not os.path.exists(exe) or os.path.getmtime(exe) < os.path.getmtime(os.path.join(HERE, 'preview.c')):
        subprocess.check_call(['clang', '-w', '-O2', '-framework', 'OpenGL', os.path.join(HERE, 'preview.c'), '-o', exe])
    ppm = os.path.join(BUILD, 'preview_%s.ppm' % name)
    png = os.path.join(BUILD, 'preview_%s.png' % name)
    az = sys.argv[7] if len(sys.argv) > 7 else '0'
    subprocess.check_call([exe] + files + [ppm, el, az, pitch, fov, w, h])
    subprocess.check_call(['sips', '-s', 'format', 'png', ppm, '--out', png], stdout=subprocess.DEVNULL)
    print(png)

main()
