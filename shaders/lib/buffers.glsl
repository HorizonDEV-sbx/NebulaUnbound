// Render-target formats and clear behaviour (parsed by Iris/OptiFine from the comment block).
// See docs/ARCHITECTURE.md §3 for what each buffer holds.
/*
const int colortex0Format  = RGBA16F;
const int colortex1Format  = RGBA8;
const int colortex2Format  = RGBA16;
const int colortex3Format  = RGBA8;
const int colortex4Format  = RGBA16F;
const int colortex5Format  = RGBA16F;
const int colortex6Format  = RGBA16F;
const int colortex7Format  = RGBA16;
const int colortex8Format  = RGBA16F;
const int colortex9Format  = RGBA16F;   // 512x513: rows 0-511 colored light volume, (0,512) exposure
const int colortex10Format = RGBA16F;
const int colortex11Format = R32F;
const int colortex12Format = RGBA16;
const int colortex13Format = RGBA16F;
const int colortex14Format = RGBA32F;   // ReSTIR reservoir: sample position, W
const int colortex15Format = RGBA16F;   // ReSTIR reservoir: sample radiance, M
const int shadowcolor1Format = RGBA8;   // voxel volume (bottom quarter of the shadow map)
*/
const vec4 colortex0ClearColor = vec4(0.0, 0.0, 0.0, 0.0);
const bool colortex4Clear  = false;
const bool colortex14Clear = false;
const bool colortex15Clear = false;
const bool shadowcolor1Clear = true;
const vec4 shadowcolor1ClearColor = vec4(0.0, 0.0, 0.0, 0.0);
const bool shadowcolor1Nearest = true;
const bool colortex5Clear  = false;
const bool colortex6Clear  = false;
const bool colortex9Clear  = false;
const bool colortex11Clear = false;
