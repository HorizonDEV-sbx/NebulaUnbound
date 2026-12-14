// Shared uniform declarations. Unused ones are stripped by the GLSL compiler.
#ifndef UNIFORMS_GLSL
#define UNIFORMS_GLSL

uniform sampler2D colortex0, colortex1, colortex2, colortex3, colortex4, colortex5, colortex6;
uniform sampler2D colortex7, colortex8, colortex9, colortex10, colortex11, colortex12, colortex13, colortex14, colortex15;
uniform sampler2D depthtex0, depthtex1, depthtex2;
uniform sampler2D shadowtex0;
uniform sampler2DShadow shadowtex1;
uniform sampler2D shadowcolor0, shadowcolor1;
uniform sampler2D noisetex;

uniform mat4 gbufferModelView, gbufferModelViewInverse;
uniform mat4 gbufferProjection, gbufferProjectionInverse;
uniform mat4 gbufferPreviousModelView, gbufferPreviousProjection;
uniform mat4 shadowModelView, shadowModelViewInverse;
uniform mat4 shadowProjection, shadowProjectionInverse;

uniform vec3  cameraPosition, previousCameraPosition;
uniform vec3  sunPosition, moonPosition, shadowLightPosition, upPosition;
uniform vec3  skyColor, fogColor;
uniform float viewWidth, viewHeight, aspectRatio;
uniform float near, far;
uniform float frameTimeCounter, frameTime;
uniform float rainStrength, wetness;
uniform float sunAngle;
uniform float centerDepthSmooth;
uniform float eyeAltitude;
uniform float nightVision, blindness, darknessFactor;
uniform int   frameCounter, worldTime, worldDay, moonPhase;
uniform int   isEyeInWater;
uniform int   renderStage;
uniform int   heldBlockLightValue, heldBlockLightValue2;
uniform ivec2 eyeBrightnessSmooth;
uniform vec4  entityColor;

#ifdef DISTANT_HORIZONS
uniform sampler2D dhDepthTex0, dhDepthTex1;
uniform mat4  dhProjection, dhProjectionInverse, dhPreviousProjection;
uniform float dhNearPlane, dhFarPlane;
uniform int   dhRenderDistance;
#endif

#endif
