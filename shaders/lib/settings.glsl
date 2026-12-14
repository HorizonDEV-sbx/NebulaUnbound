// =====================================================================================
//  Nebula: Unbound — user settings
//  Every `#define X value // [a b c]` line becomes an option in the shader menu.
//  Defaults here == the "QUALITY" profile (see shaders.properties for the others).
// =====================================================================================
#ifndef SETTINGS_GLSL
#define SETTINGS_GLSL

// ---------------------------------------------------------------- Shadows
const int   shadowMapResolution = 2048;   // [1024 1536 2048 3072 4096 6144 8192]
const float shadowDistance      = 160.0;  // [64.0 96.0 128.0 160.0 192.0 256.0 320.0 384.0 512.0]
const float shadowDistanceRenderMul = 1.0;
const float sunPathRotation     = -30.0;  // [-60.0 -50.0 -40.0 -35.0 -30.0 -25.0 -20.0 -15.0 -10.0 0.0 10.0 20.0 30.0]
const bool  shadowtex1HardwareFiltering = true;
const bool  shadowtex0Nearest = true;
const bool  shadowcolor0Nearest = false;

#define SHADOW_DISTORTION 0.85        // [0.70 0.75 0.80 0.85 0.90 0.95]
#define SHADOW_FILTER_SAMPLES 12      // [4 8 12 16 24 32]
#define SHADOW_BLOCKER_SAMPLES 8      // [4 6 8 12 16]
#define SUN_ANGULAR_SIZE 1.0          // [0.25 0.5 0.75 1.0 1.5 2.0 3.0 4.0]
#define COLORED_SHADOWS
#define CONTACT_SHADOWS
#define CONTACT_SHADOW_STEPS 8        // [4 6 8 12 16]
#define WATER_CAUSTICS

// ---------------------------------------------------------------- Global illumination
#define GI_ENABLED
#define GI_RAYS 1                     // [1 2 3 4]
#define GI_STEPS 12                   // [6 8 10 12 16 20 24 32]
#define GI_RADIUS 12.0                // [4.0 6.0 8.0 12.0 16.0 24.0 32.0]
#define GI_STRENGTH 1.0               // [0.25 0.5 0.75 1.0 1.25 1.5 2.0]
#define GI_HISTORY 24                 // [8 12 16 24 32 48 64]
#define GI_DENOISE                    // a-trous spatial filter pass 1
#define GI_DENOISE_WIDE               // a-trous spatial filter pass 2 (wider)

// ---------------------------------------------------------------- Phase 2: voxel world
// The terrain around the player is voxelized every frame in the shadow pass (geometry shader,
// works on OpenGL 4.1 / macOS: no compute shaders or image stores). Volume: shadowMapResolution/16
// blocks wide (2048 -> 128 x 64 x 128), stored in the bottom quarter of shadowcolor1.
#define VOXEL_PATH_TRACING            // GI rays traced through the voxel world + ReSTIR resampling
#define VOXEL_TRACE_STEPS 48          // [24 32 48 64 96] voxels crossed per GI ray
#define RESTIR_SPATIAL_SAMPLES 4      // [0 2 3 4 6 8] neighbours reused per pixel
#define RESTIR_SPATIAL_RADIUS 24.0    // [8.0 16.0 24.0 32.0 48.0] pixels
#define RESTIR_MAX_HISTORY 16         // [4 8 12 16 24 32] temporal reservoir length (frames)
#define COLORED_BLOCKLIGHT            // light from torches, lava, lanterns... spreads with its own colour
#define COLORED_LIGHT_SATURATION 1.0  // [0.0 0.25 0.5 0.75 1.0 1.25 1.5]
const float voxelDistance = 64.0;     // Iris `shadow.culling = reversed`: no shadow culling within this radius

// ---------------------------------------------------------------- Lighting
#define SUN_ILLUMINANCE 14.0          // [6.0 8.0 10.0 12.0 14.0 16.0 20.0]
#define MOON_ILLUMINANCE 0.035        // [0.01 0.02 0.035 0.05 0.08 0.12]
#define BLOCKLIGHT_TEMPERATURE 2700   // [1800 2000 2200 2400 2700 3000 3500 4000 5000]
#define BLOCKLIGHT_STRENGTH 1.0       // [0.25 0.5 0.75 1.0 1.25 1.5 2.0 3.0]
#define EMISSION_STRENGTH 4.0         // [1.0 2.0 3.0 4.0 6.0 8.0 12.0]
#define MIN_LIGHT 0.004               // [0.0 0.001 0.002 0.004 0.008 0.016]
#define SSS_STRENGTH 1.0              // [0.0 0.25 0.5 0.75 1.0 1.5 2.0]

// ---------------------------------------------------------------- Materials
#define NORMAL_MAPPING
#define SPECULAR_MAPPING
#define POM_ENABLED
#define POM_SAMPLES 32                // [8 16 24 32 48 64 96]
#define POM_DEPTH 0.25                // [0.05 0.1 0.15 0.2 0.25 0.3 0.4 0.5]
#define POM_DISTANCE 32.0             // [8.0 16.0 24.0 32.0 48.0 64.0]
#define POM_SHADOW
#define AUTO_PBR                      // smoothness/metalness for well-known blocks when the pack has no specular map
#define RAIN_PUDDLES
#define PUDDLE_AMOUNT 0.6             // [0.0 0.2 0.4 0.6 0.8 1.0]
#define WAVING_PLANTS
#define WAVING_SPEED 1.0              // [0.25 0.5 0.75 1.0 1.5 2.0]

// ---------------------------------------------------------------- Reflections
#define SSR_ENABLED
#define SSR_STEPS 24                  // [8 12 16 24 32 48 64]
#define SSR_REFINE 4                  // [0 2 4 6 8]
#define SSR_ROUGH_REFLECTIONS

// ---------------------------------------------------------------- Water
#define WATER_SPEED 1.0               // [0.25 0.5 0.75 1.0 1.5 2.0 3.0] how fast the waves move
#define WATER_WAVE_HEIGHT 0.6         // [0.0 0.2 0.4 0.6 0.8 1.0 1.5]
#define WATER_ABSORPTION 1.0          // [0.25 0.5 0.75 1.0 1.5 2.0 3.0]
#define WATER_REFRACTION 0.5          // [0.0 0.25 0.5 0.75 1.0]

// ---------------------------------------------------------------- Atmosphere
#define SKY_SAMPLES 16                // [8 12 16 24 32]
#define VOLUMETRIC_CLOUDS
#define CLOUD_STEPS 24                // [8 12 16 24 32 48 64]
#define CLOUD_LIGHT_STEPS 5           // [2 3 4 5 6 8]
#define CLOUD_COVERAGE 0.45           // [0.2 0.3 0.35 0.4 0.45 0.5 0.55 0.6 0.7 0.8]
#define CLOUD_ALTITUDE 900.0          // [400.0 600.0 800.0 900.0 1200.0 1600.0]
#define CLOUD_THICKNESS 700.0         // [300.0 500.0 700.0 900.0 1200.0]
#define CLOUD_SPEED 1.0               // [0.0 0.5 1.0 2.0 4.0]

// Night sky
#define AURORA                        // aurora borealis on clear nights
#define AURORA_BRIGHTNESS 1.0         // [0.25 0.5 0.75 1.0 1.5 2.0 3.0]
#define AURORA_FREQUENCY 2            // [0 1 2 3] 0 = rare, 1 = some nights, 2 = most nights, 3 = every night
#define AURORA_SPEED 1.0              // [0.0 0.5 1.0 2.0 4.0]
#define AURORA_STEPS 24               // [12 16 24 32 48]

// The End
#define END_SATURN                    // Saturn in the sky of the End
#define END_SKY_BRIGHTNESS 1.0        // [0.25 0.5 0.75 1.0 1.5 2.0]
#define END_LIGHT_ILLUMINANCE 2.0     // [0.5 1.0 1.5 2.0 3.0 4.0] light of the distant star lighting the End islands
#define VOLUMETRIC_FOG
#define VL_STEPS 12                   // [6 8 10 12 16 24 32]
#define FOG_DENSITY 1.0               // [0.0 0.25 0.5 0.75 1.0 1.5 2.0 3.0]
#define FOG_HEIGHT 72.0               // [32.0 48.0 63.0 72.0 96.0 128.0]
#define BORDER_FOG

// ---------------------------------------------------------------- Camera / post
#define TAA_ENABLED
#define TAA_SHARPNESS 0.35            // [0.0 0.1 0.2 0.35 0.5 0.75 1.0]
//#define DOF_ENABLED
#define DOF_SAMPLES 48                // [16 24 32 48 64 96]
#define DOF_APERTURE 2.8              // [1.0 1.4 2.0 2.8 4.0 5.6 8.0 11.0 16.0]
#define DOF_FOCAL_LENGTH 50.0         // [24.0 35.0 50.0 85.0 135.0 200.0]
#define DOF_ANAMORPHIC 1.0            // [1.0 1.25 1.5 2.0]
#define MOTION_BLUR
#define MOTION_BLUR_STRENGTH 0.5      // [0.1 0.25 0.5 0.75 1.0]
#define MOTION_BLUR_SAMPLES 8         // [4 6 8 12 16]
#define BLOOM_ENABLED
#define BLOOM_STRENGTH 0.06           // [0.0 0.02 0.04 0.06 0.08 0.12 0.16 0.24]
#define NIGHT_VISION_SHIFT 0.7       // [0.0 0.3 0.5 0.7 0.85 1.0] night desaturation + blue shift (Purkinje effect)
#define SUN_STARBURST 0.35            // [0.0 0.15 0.25 0.35 0.5 0.75 1.0] aperture diffraction spikes (6-blade iris)
#define SUN_GLARE 1.0                 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0 3.0] lens veiling glare around the sun/moon
#define AUTO_EXPOSURE
#define EXPOSURE_BIAS 0.0             // [-2.0 -1.5 -1.0 -0.5 0.0 0.5 1.0 1.5 2.0]
#define EXPOSURE_SPEED 1.5            // [0.5 1.0 1.5 2.0 3.0 5.0]
#define MANUAL_EXPOSURE 1.0           // [0.25 0.5 1.0 2.0 4.0]

#define TONEMAP 0                     // [0 1 2] 0 = AgX, 1 = ACES (fitted RRT+ODT), 2 = Lottes
#define GRADE_SATURATION 0.95         // [0.5 0.6 0.7 0.75 0.8 0.85 0.9 1.0 1.1 1.2]
#define GRADE_CONTRAST 1.2            // [0.9 1.0 1.05 1.1 1.12 1.15 1.2 1.3]
#define GRADE_TEMPERATURE -0.25       // [-1.0 -0.75 -0.5 -0.35 -0.25 -0.15 0.0 0.15 0.3 0.5]
#define GRADE_SHADOW_TINT 0.5         // [0.0 0.25 0.5 0.75 1.0] teal shadows strength
#define VIGNETTE 0.25                 // [0.0 0.1 0.2 0.25 0.35 0.5]
#define FILM_GRAIN 0.15               // [0.0 0.05 0.1 0.15 0.25 0.4]
//#define CHROMATIC_ABERRATION
#define CA_STRENGTH 0.5               // [0.25 0.5 0.75 1.0 1.5 2.0]
#define CINEMATIC_BARS 0              // [0 1] 2.39:1 letterbox

// ---------------------------------------------------------------- Debug
#define DEBUG_VIEW 0                  // [0 1 2 3 4 5 6] 0 off, 1 albedo, 2 normals, 3 GI, 4 shadows, 5 specular, 6 clouds/fog

// Iris/OptiFine only list a boolean option in the menu when a plain `#ifdef NAME` appears
// somewhere in the sources: compound `#if defined A && defined B` does not count.
#ifdef COLORED_SHADOWS
#endif
#ifdef CONTACT_SHADOWS
#endif
#ifdef WATER_CAUSTICS
#endif
#ifdef GI_ENABLED
#endif
#ifdef GI_DENOISE
#endif
#ifdef GI_DENOISE_WIDE
#endif
#ifdef VOXEL_PATH_TRACING
#endif
#ifdef COLORED_BLOCKLIGHT
#endif
#ifdef NORMAL_MAPPING
#endif
#ifdef SPECULAR_MAPPING
#endif
#ifdef POM_ENABLED
#endif
#ifdef POM_SHADOW
#endif
#ifdef AUTO_PBR
#endif
#ifdef RAIN_PUDDLES
#endif
#ifdef WAVING_PLANTS
#endif
#ifdef SSR_ENABLED
#endif
#ifdef SSR_ROUGH_REFLECTIONS
#endif
#ifdef AURORA
#endif
#ifdef END_SATURN
#endif
#ifdef VOLUMETRIC_CLOUDS
#endif
#ifdef VOLUMETRIC_FOG
#endif
#ifdef BORDER_FOG
#endif
#ifdef TAA_ENABLED
#endif
#ifdef DOF_ENABLED
#endif
#ifdef MOTION_BLUR
#endif
#ifdef BLOOM_ENABLED
#endif
#ifdef AUTO_EXPOSURE
#endif
#ifdef CHROMATIC_ABERRATION
#endif

// ---------------------------------------------------------------- Derived switches (not options)
#if defined VOXEL_PATH_TRACING && defined GI_ENABLED
  #define NU_VOXEL_PT 1
#endif
#if defined NU_VOXEL_PT || defined COLORED_BLOCKLIGHT
  #define NU_VOXELIZE 1
#endif

#endif
