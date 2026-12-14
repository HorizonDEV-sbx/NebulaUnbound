# Generate the per-dimension entry files: shaders/world1/ (The End) = every root program
# with `#define DIM_END`. Iris/OptiFine load world1/ instead of the root while in the End.
# Run after adding or renaming a root program (build.sh does it automatically).
import glob, os, shutil
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'shaders')
DIMS = {'world1': 'DIM_END'}
for folder, define in DIMS.items():
    out = os.path.join(ROOT, folder)
    shutil.rmtree(out, ignore_errors=True); os.makedirs(out)
    for f in sorted(glob.glob(ROOT + '/*.vsh') + glob.glob(ROOT + '/*.fsh') + glob.glob(ROOT + '/*.gsh')):
        src = open(f).read()
        first, rest = src.split('\n', 1)
        open(os.path.join(out, os.path.basename(f)), 'w').write('%s\n#define %s\n%s' % (first, define, rest))
