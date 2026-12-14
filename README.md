# Nebula: Unbound

A cold, cinematic, physically based shader pack for Minecraft **1.20 → 26.4** on **Iris** (Fabric / NeoForge) and **Oculus** (Forge 1.20.1).

## Install
Download the zip from *Releases* and drop it into `.minecraft/shaderpacks/`, or zip `shaders/` yourself (it must sit at the zip root).
Pick a profile under *Shader Pack Settings → Profile*.

Requirements: Iris 1.6+ (1.12.4+ for MC 26.4, OpenGL backend) or Oculus 1.6+. Distant Horizons is optional.
A LabPBR 1.3 resource pack is recommended; without one, *Auto PBR* gives vanilla blocks plausible materials.

## Layout
```
shaders/
  shaders.properties   menu, profiles, pass toggles, blend modes, buffer sizes
  block/item/entity.properties, lang/en_us.lang
  *.vsh / *.fsh        thin entry points (one #include each)
  program/             pass bodies (gbuffers_solid, forward, deferred_*, composite_*, final, dh, shadow, prepare)
  lib/                 settings, atmosphere, clouds, fog, shadows, brdf, raytrace, materials, water, ...
docs/                  ARCHITECTURE.md, PERFORMANCE.md, VOXY.md
tools/                 offline compile + link checker (macOS): ./tools/build.sh
```

## Status
* **Phase 1:** complete raster + screen-space path traced pipeline: physical sky, PCSS, SSR, water, clouds, fog, LabPBR, POM, SSS, DOF, bloom, TAA. Tested in-game (Iris, macOS).
* **Sky:** aurora borealis on clear nights, more active on some nights than others. In the End the sky is deep space: a galaxy band, nebulae, coloured stars and a ray traced Saturn with its rings.
* **Phase 2:** voxel path tracing with ReSTIR GI (temporal + spatial reuse) and colored block light that propagates through the world. The voxel world is built by a geometry shader in the shadow pass, with no compute shaders, so it also runs on macOS OpenGL 4.1. Quality/Ultra/Extreme turn on path tracing, Balanced keeps only colored light, and Performance turns both off.
