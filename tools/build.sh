#!/bin/sh
# macOS only: build the offline GLSL checkers, then compile+link every program in 4 option variants x (DH on/off).
set -e
cd "$(dirname "$0")"; mkdir -p build
clang -w -framework OpenGL glcheck.c -o build/glcheck
clang -w -framework OpenGL gllink.c -o build/gllink
python3 gen_dims.py
python3 check.py
cd build/out && for v in default_0 default_1 performance_0 extreme_1 debug6_1 ssgi_0 lightonly_0 end_0 end_1 noaurora_0; do
  args=""; for f in ${v}_*.vsh; do args="$args $f ${f%.vsh}.fsh"; [ -f "${f%.vsh}.gsh" ] && args="$args ${f%.vsh}.gsh"; done
  echo "link $v: $(../gllink $args | tail -1)"
done
