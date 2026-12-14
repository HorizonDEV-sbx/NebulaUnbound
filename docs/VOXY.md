# Voxy support: status

Voxy does not use Iris's `dh_*` programs. A pack opts in through Voxy-specific uniforms and a
mapping/patch file. That API is documented only in the `#docs` channel of Cortex's Discord
(the official Iris docs page for Voxy just links there), so it isn't implemented here yet.

What the pack already provides, so the adapter stays small:

* **G-buffer contract.** Any LOD renderer only needs to write colortex1/2/3/12 the way
  `program/dh.glsl` does: albedo + `MAT_DH`, octahedral normal + lightmap, a LabPBR specular
  texel, and the geometric normal + AO.
* **Lighting is LOD-aware.** `deferred4` already treats LOD pixels specially: shadows from
  the lightmap beyond the shadow distance, no screen-space GI trace, border fog on LOD distance.

To finish it: paste the Voxy shader docs (or the patch-file format), and I'll add `voxy.json` plus
the adapter.
