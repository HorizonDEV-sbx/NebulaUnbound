# In-game test checklist (phase 1)

Installed as `NebulaUnbound-phase1.zip` in the CurseForge instances **Shaders** (Iris 26.3),
**Shaders Vecchio** (Iris 1.21.1) and **Shaders + Vecchio** (Oculus, Forge 1.20.1).
Start with **Shaders** (newest Iris), Quality profile, render distance 12–16.

## 1. Does it load?
Select the pack. If the screen is black, magenta, or Iris shows an error, just tell Claude which
instance it was. Claude reads `logs/latest.log` from the instance folder directly, so you don't
need to copy anything.

## 2. Look-checks (5 minutes)
| Where | What should happen | Likely culprit if wrong |
|---|---|---|
| Open field, midday | Soft blue sky, cool-toned image, sharp shadows that blur with distance | sky texture / `prepare` |
| Under trees | Leaves glow green against the sun, soft bounce light on the ground | SSS / GI |
| Cave entrance → inside | Light fades smoothly; no sky-blue glow deep inside | GI sky gating |
| Torch in a dark room | Warm falloff, bright near the torch | block light |
| Lake | Ripples, refraction, reflections, teal depth; caustics on the floor | water / caustics |
| Look at the sky | Volumetric clouds that move, god rays near the sun | clouds / fog |
| Sunset → night | Orange horizon, then a dark-blue moonlit night (not pitch black) | atmosphere / exposure |
| `/weather rain` | Darker wet ground, puddles on flat exposed blocks | puddles |
| Stand still, then turn fast | No smearing or ghost trails | TAA |
| Walk up to a wall with a LabPBR pack | Depth and bumps from parallax (if the pack has a height map) | POM direction |

Use **Debug → Debug View** (Albedo / Normals / GI / Shadows / Specular / Clouds) to isolate one system.

## 3. Performance
Press F3 and note the FPS for each profile in the same spot. The Mac's numbers don't transfer to
the RX 6700 XT, but relative costs (which profile or option hurts most) do.

## 4. Other versions
Repeat step 1 in **Shaders Vecchio** (Iris 1.21.1) and **Shaders + Vecchio** (Oculus 1.20.1).
