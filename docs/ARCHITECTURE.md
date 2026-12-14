# Nebula: Unbound — Architecture

Cold, cinematic, physically based shader pack for **Iris** (Fabric / NeoForge) and **Oculus** (Forge).
Target: AMD RX 6700 XT, 1080p, 40–65 FPS on *Quality* / *Ultra*.

> Name alternatives if you want something less "space-y" for a cold photoreal look:
> **Penumbra**, **Overcast**, **Northlight**. The code uses the `NEBULA_` prefix only in comments,
> so renaming the pack is just the folder name + `lang/en_us.lang`.

---

## 1. Design principles

1. **One shared program body, many thin entry points.** Every root program (`gbuffers_terrain.fsh`,
   `composite3.fsh`, …) is 3–4 lines: `#version`, a stage define, a program define, and one `#include`
   from `program/`. All real code lives in `program/` (pass bodies) and `lib/` (reusable modules).
2. **Vertex/fragment balance.** Anything constant across a draw or a fullscreen pass is computed in
   the vertex shader and passed as `flat` varyings (sun/moon/sky colors, exposure, light vectors,
   TBN, atlas tile bounds for POM, TAA jitter). Fullscreen passes have 4 vertices and ~2 M fragments
   at 1080p, so moving one atmosphere evaluation from fragment to vertex saves ~2 M evaluations.
3. **Lighting is demodulated.** GI is stored as *irradiance* (no albedo), so the denoiser blurs
   light, not textures.
4. **Every expensive feature is a pass that can be switched off** via `program.<name>.enabled`
   in `shaders.properties`, so disabling a feature really removes its GPU cost.
5. **Only Iris-1.6-era features in the core path** (Oculus is an Iris 1.6 port): RENDERTARGETS,
   custom buffer sizes, `prepare`, `program.X.enabled`, per-buffer blend. No compute shaders,
   custom images or SSBOs anywhere, so the whole pack (phase 2 included) runs on macOS OpenGL 4.1:
   the voxel world is written by a geometry shader in the shadow pass, light propagation and
   ReSTIR are fragment passes. `iris.features.optional` only adds precision when available.

## 2. Frame graph

```
prepare        Sky-view LUT (rows 0-126) + light colors (row 127) + sun Mie (rows 128-254) -> colortex4 256x256
shadow         Distorted shadow map (top 3/4), colored translucent shadows, water caustics -> shadowtex0/1, shadowcolor0
  (.gsh)       + voxel world: 1 texel per terrain block around the player (bottom 1/4) -> shadowcolor1
dh_shadow      Distant Horizons LODs into the same shadow map
prepare1       Colored block light: one propagation step per frame, 64^3 blocks  -> colortex9 (512x512 area)
gbuffers_*     Opaque G-buffer: albedo / normal+lightmap / LabPBR specular / geo normal
dh_terrain     DH LODs into the same G-buffer
deferred       GI rays: voxel DDA path tracing (or SSGI) + ReSTIR temporal reuse -> colortex10, reservoirs colortex14/15
deferred1      ReSTIR spatial reuse (voxel PT only)                         -> colortex10
deferred2      Temporal accumulation (reprojection + depth rejection)        -> colortex6 (+ depth colortex11)
deferred3/4    A-trous spatial denoise (edge-stopping on depth + normal)    -> colortex10
deferred5      Deferred lighting: GGX direct + PCSS + SSS + GI + colored block light + sky -> colortex0
gbuffers_water Translucents: water writes surface data, glass is forward-shaded -> colortex0 / colortex7
composite      Water (refraction, absorption, caustics) + SSR (water/metal/wet) -> colortex0
composite1     Quarter-res volumetrics: clouds + fog + god rays             -> colortex8 / colortex13
composite2     Bilateral upsample + composite volumetrics, underwater fog   -> colortex0
composite3     TAA (Catmull-Rom history, YCoCg variance clipping)           -> colortex0 + colortex5
composite4     Depth of field (physical CoC, 64-tap gather bokeh)           -> colortex0
composite5     Camera motion blur                                           -> colortex0
composite6     Auto exposure (log-average, temporally smoothed)             -> colortex9 texel (0,512)
final          Bloom (mip pyramid), exposure, AgX/ACES, cold grade, CA, grain, sharpen
```

## 3. Buffer layout

| Buffer      | Format   | Contents                                                          | Clear |
|-------------|----------|-------------------------------------------------------------------|-------|
| colortex0   | RGBA16F  | HDR scene. Before `deferred5`, accumulates additive emissive overlays (eyes, glint) | yes (black) |
| colortex1   | RGBA8    | albedo.rgb (sRGB), material id / 255                              | yes |
| colortex2   | RGBA16   | shading normal (octahedral, rg), lightmap (ba)                    | yes |
| colortex3   | RGBA8    | LabPBR specular (smoothness, F0/metal, porosity/SSS, emission)    | yes |
| colortex4   | RGBA16F  | 256x256: sky-view LUT rows 0-126, row 127 = sun, moon, ambient colors, sun Mie (no phase) rows 128-254 | no  |
| colortex5   | RGBA16F  | TAA history (HDR, pre-exposure)                                   | no  |
| colortex6   | RGBA16F  | GI history: irradiance.rgb, history length                        | no  |
| colortex7   | RGBA16   | translucent surface: normal oct (rg), mask (b), smoothness (a)    | yes |
| colortex8   | RGBA16F  | quarter-res clouds: scatter.rgb, transmittance                    | yes |
| colortex9   | RGBA16F  | 512x513: colored light volume 64³ (8x8 tiles of 64x64, one per Y slice); texel (0,512) = smoothed exposure | no  |
| colortex10  | RGBA16F  | GI raw / denoise ping-pong: irradiance.rgb, AO                    | yes |
| colortex11  | R32F     | previous frame linear depth (GI reprojection)                     | no  |
| colortex12  | RGBA16   | geometric normal oct (rg), vanilla AO × texture AO (b)            | yes |
| colortex13  | RGBA16F  | quarter-res fog/god rays: inscatter.rgb, transmittance            | yes |
| colortex14  | RGBA32F  | ReSTIR reservoir: sample position relative to the camera, W       | no  |
| colortex15  | RGBA16F  | ReSTIR reservoir: sample radiance, M                              | no  |
| shadowcolor1| RGBA8    | voxel world in the bottom quarter: sqrt(albedo or light colour), flags (occupied, solid, light level) | yes |

Material ids (colortex1.a × 255): see `lib/materials.glsl`.

## 4. Lighting model

* **Direct sun/moon**: GGX specular (height-correlated Smith), Lambert diffuse weighted by `(1-F)`,
  LabPBR hardcoded metals use measured F0 tables.
* **Shadows**: distorted cascade-free map; PCSS (blocker search on raw `shadowtex0`,
  hardware PCF on `shadowtex1`), colored translucent tint via `shadowcolor0`, screen-space
  contact shadows for the last few centimetres that the map can't resolve.
* **Sub-surface scattering**: shadow-map thickness → `exp(-thickness·σ)` transmission with a
  forward-scattering phase, only on SSS materials (LabPBR blue ≥ 65 or foliage ids).
* **Global illumination (screen-space path tracing)**: see comments in `lib/gi.glsl`.
  One cosine-distributed ray per pixel per frame, ray-marched in view space. Hits read the *previous
  frame's final HDR color* (reprojected) — this is what gives multi-bounce GI for free: last frame's
  image already contains last frame's GI. Misses read the sky LUT, gated by the sky lightmap so
  caves don't glow. Temporal accumulation (up to 32 frames) + 2 à-trous passes.
* **Phase 2 (pending confirmation)**: voxel path tracing. The shadow pass voxelizes a 256³ region into
  an Iris custom image; a compute pass traces rays (DDA) with world-space ReSTIR GI (temporal +
  spatial reservoir reuse) and a floodfilled colored block-light volume. The screen-space tracer stays as
  the fallback for Oculus / GPUs without image load-store.

## 5. Compatibility matrix

| Loader | MC versions | Status |
|---|---|---|
| Iris (Fabric / NeoForge) | 1.20.x – 26.4 | Full. Iris 1.12.4+ for 26.4; use the **OpenGL** backend (Iris's Vulkan path is experimental). |
| Oculus (Forge) | 1.20.1 | Core pipeline. Oculus tracks Iris 1.6/1.7 and does not ship for newer versions; on NeoForge 1.21+ use Iris for NeoForge. |
| Distant Horizons | any supported by Iris | `dh_terrain`, `dh_water`, `dh_shadow` implemented; DH textures used when `DISTANT_HORIZONS_TEXTURES` is defined (Iris 1.11.4+). |
| Voxy | Iris builds with Voxy integration | **Not wired yet.** Voxy patches packs through its own uniforms and mapping files, documented only in Cortex's Discord. The G-buffer layout is LOD-agnostic (`program/dh.glsl` shows the contract), so a Voxy patch is a small adapter. See `docs/VOXY.md`. |

## 5. Phase 2: voxel world, colored light, path traced GI

* **Voxelization** (`program/shadow.glsl`, `lib/voxel.glsl`). The shadow geometry shader copies
  every terrain triangle within the volume into a tiny quad over its block's texel in
  `shadowcolor1`. The volume is `shadowMapResolution/16` blocks wide and 64 tall (128×64×128 at
  2048), 16 slices per row in the bottom quarter of the map; the shadow itself is squeezed
  into the top 3/4 (`SHADOW_MAP_Y_SCALE`). A block is *solid* when a full cube face lands on
  it (all three vertices on block corners). Light level comes from `at_midBlock.w`
  (`BLOCK_EMISSION_ATTRIBUTE`) or from an id table. `shadow.culling = reversed` keeps the
  blocks behind the player.
* **Colored block light** (`program/prepare_floodfill.glsl`, `lib/floodfill.glsl`). A 64³
  light volume, one propagation step per frame through non-solid voxels, shifted when the
  camera crosses a block. The lighting pass keeps the vanilla lightmap for the intensity
  (exact occlusion, works with DH/out of range) and takes only the colour from the volume.
* **Voxel path tracing**. One cosine ray per pixel, Amanatides–Woo DDA. A hit visible last frame
  reuses the final image (infinite bounces over time). Otherwise it is shaded from the voxel:
  albedo × (sun with shadow map + sky + colored block light). Pixels outside the volume use SSGI.
* **ReSTIR GI** (`lib/restir.glsl`). Target p̂ = luminance(L)·cosθ. A temporal reservoir per
  pixel (capped at `RESTIR_MAX_HISTORY`) and spatial reuse from `RESTIR_SPATIAL_SAMPLES`
  neighbours with depth/normal rejection and a distance-ratio Jacobian, without a visibility
  ray. Output goes into the same colortex10, so temporal accumulation and the denoiser
  run unchanged.

## 6. Night sky and The End

* **Aurora** (`lib/aurora.glsl`), added in `composite2` behind the clouds and in water
  reflections. The aurora is a set of vertical emission sheets: a ray march through heights
  100–250 km finds where the ray crosses a warped 2D "footprint" field. It has a sharp green
  lower edge (O 557.7 nm) that fades into magenta above (O 630 nm + N₂). How active it is
  changes every in-game day (`worldDay`) and depends on `AURORA_FREQUENCY`.
* **The End** (`shaders/world1/`, generated by `tools/gen_dims.py` with `#define DIM_END`).
  * There is no atmosphere: `sampleSky()` returns the space background, so reflections and
    GI see space too. The background has a galaxy band with a warm core, dust lanes,
    unresolved star clouds and emission nebulae.
  * `spaceCelestial()` adds coloured stars and an analytically ray traced Saturn. Saturn is
    an oblate sphere with banded albedo. Its rings have the C/B/A rings, the Cassini
    division, the Encke gap and ringlets, and each casts a shadow on the other.
  * A distant star lights the islands (`END_LIGHT_ILLUMINANCE`). Clouds, the sun glare and
    the aurora are off, and sky light counts as full, since the End is open space.
