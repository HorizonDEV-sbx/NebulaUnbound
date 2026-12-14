# Performance notes: AMD RX 6700 XT, 1080p

> **These are design-time cost estimates, not measurements.** The pack compiles and links
> offline, but nobody has profiled it in-game yet. Measure with the Iris debug overlay / RGP
> and adjust the profiles in `shaders.properties`.

## Estimated cost per pass (QUALITY profile)

| Pass | What | Est. ms |
|---|---|---|
| shadow | 2048², terrain + entities + translucent, + voxel quads (geometry shader) | 1.5–3.0 |
| prepare | 256×127 sky LUT + 3 light texels + sun Mie | < 0.1 |
| prepare1 | colored light propagation, 262k texels × 6 fetches | 0.2–0.4 |
| gbuffers | POM 32 samples within 32 blocks | 1.0–2.0 |
| deferred (voxel PT + ReSTIR temporal) | 1 ray × up to 48 DDA steps, full res | 2.0–3.5 |
| deferred1 (ReSTIR spatial) | 4 neighbours | 0.4–0.7 |
| deferred2–4 | temporal + 2 à-trous passes | 0.6–1.0 |
| deferred5 | PCSS 8+12 taps, contact shadows, SSS, light volume (8 fetches) | 1.6–2.7 |
| composite (water + SSR) | 24 steps + 4 refine on smooth pixels only | 0.5–1.5 |
| composite1 | quarter-res clouds 24×5 + fog 12 | 1.5–3.0 |
| composite2–6 + final | upsample, TAA, motion blur, exposure, bloom, grade | 1.0–1.5 |
| **Total** | | **≈ 12–21 ms → 48–80 FPS GPU-bound** |

Minecraft's CPU side (chunk meshing, entities) often caps FPS before the GPU does at 1080p.

## Recommended settings on a 6700 XT

* **Day-to-day play: QUALITY.** Render distance 16–24, shadow distance 160.
* **Screenshots / cinematics: ULTRA**, plus Depth of Field on, Motion Blur 0.5, Cinematic Bars.
* **With Distant Horizons: BALANCED**, DH render distance 256–512. DH LODs skip the screen-space GI and SSR passes, but they cost in the shadow pass. Lower `shadowDistance` to 128 if the shadow pass shows up as the bottleneck.
* **What to turn down first:** Voxel Ray Length (32) or Voxel Path Tracing off (BALANCED keeps colored light), then Cloud Steps (16), then GI Steps (8), then Shadow Filter Samples (8), then Shadow Resolution (1536). In-game, POM is the most expensive feature for its visual impact.
* **RDNA2 specifics:** 16F render targets are full-rate on RDNA2, so leave the formats alone. The 96 MB Infinity Cache comfortably holds the 1080p G-buffer (about 60 MB). At 1440p, use BALANCED.

## Why it scales

* `program.<pass>.enabled` removes disabled passes entirely; they aren't just early-outs.
* Clouds and fog render at ¼ resolution, using a quadrant trick that works on Oculus and old Iris.
* All per-frame constants (sun, moon and ambient colors, exposure, light vectors) are fetched in vertex shaders and passed as `flat` varyings. Fullscreen passes have 4 vertices, so that work happens 4 times instead of 2 million times.
* The atmosphere is ray-marched only for 32k LUT texels per frame, never per pixel.
