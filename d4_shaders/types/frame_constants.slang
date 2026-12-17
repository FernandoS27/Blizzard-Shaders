// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The frame passes' own constants. Each pass fills CBCommon, CBOther and CBLights its own
// way, so each accessor is named for its pass; CBStatic's rows, which every program shares,
// are in scene.

#include "prelude.slangh"

namespace diablo4::frame
{
// The sun (light_sun_ps_main).

/// CBCommon 0: the cascade's depth window, in from x over 1 / y, out from z over 1 / w.
[ForceInline] public float4 cascadeWindow() { return gCommon[0]; }
/// CBCommon 1's zw: the shadow map's texel size.
[ForceInline] public float2 shadowTexelSize() { return gCommon[1].zw; }
/// CBOther 1's y [inferred]: the map's depth range, negated, which skin's thickness is over.
[ForceInline] public float shadowDepthRange() { return gOther[1].y; }
/// CBOther 6..9: the cascade's map from view space.
[ForceInline] public float4x4 shadowFromView() { return float4x4(gOther[6], gOther[7], gOther[8], gOther[9]); }
/// CBLights 0..2: the sun's direction in view space (toward the scene), the sine of its
/// soft angular radius, and its colour (w the profiled surface's specular).
[ForceInline] public float3 sunDirection() { return gLights[0].xyz; }
[ForceInline] public float sunSinAlphaSoft() { return gLights[1].w; }
[ForceInline] public float4 sunColor() { return gLights[2]; }

// The probes (ibl_ps).

/// CBOther 6..8's xyz: the view's rotation into the world, which the SH is stored in.
[ForceInline] public float3x3 viewRotationToWorld() { return float3x3(gOther[6].xyz, gOther[7].xyz, gOther[8].xyz); }
/// CBCommon 45..47: the probe's SH, a row per channel.
[ForceInline] public float4 shCoefficients(uint channel) { return gCommon[45 + channel]; }

// The local lights (light_ps).

/// CBLights 199..202, a point light: its position and 1 / radius, its colour and the
/// specular's scale, its shape (falloff bias, -, source radius, soft radius), and two
/// halves, the falloff exponent high and the profiled surface's specular low.
[ForceInline] public float4 pointLightPlace() { return gLights[199]; }
[ForceInline] public float4 pointLightColor() { return gLights[200]; }
[ForceInline] public float4 pointLightShape() { return gLights[201]; }
[ForceInline] public uint pointLightHalves() { return asuint(gLights[202].z); }
/// CBLights 383..388, a spot light: its position, axis and falloff bias, cone (1 / radius,
/// -, cos outer, cos inner), size (source radius, soft radius), falloff exponent (387.w's
/// low half) and colour.
[ForceInline] public float3 spotLightPosition() { return gLights[383].xyz; }
[ForceInline] public float4 spotLightAxis() { return gLights[384]; }
[ForceInline] public float4 spotLightCone() { return gLights[385]; }
[ForceInline] public float4 spotLightSize() { return gLights[386]; }
[ForceInline] public float spotLightExponent() { return f16tof32(asuint(gLights[387].w) & 0xFFFFu); }
[ForceInline] public float4 spotLightColor() { return gLights[388]; }
/// CBLights 698..701, a capsule light: its centre and 1 / radius, its axis and half its
/// length, its colour and its falloff's bias.
[ForceInline] public float4 capsuleLightCenter() { return gLights[698]; }
[ForceInline] public float4 capsuleLightAxis() { return gLights[699]; }
[ForceInline] public float4 capsuleLightColor() { return gLights[700]; }
[ForceInline] public float capsuleLightBias() { return gLights[701].x; }
/// CBLights 743..746 and CBOther 6..8, the character light: CBOther 6..8 carry a view
/// position into the cylinder's frame (their w and 743 place it); its direction, its
/// colour, and its bounds (the radius's fade in xy, the height's in zw).
[ForceInline] public float3x3 characterLightFrame() { return float3x3(gOther[6].xyz, gOther[7].xyz, gOther[8].xyz); }
[ForceInline] public float3 characterLightFrameOffset() { return float3(gOther[6].w, gOther[7].w, gOther[8].w); }
[ForceInline] public float3 characterLightCenter() { return gLights[743].xyz; }
[ForceInline] public float3 characterLightDirection() { return gLights[744].xyz; }
[ForceInline] public float4 characterLightColor() { return gLights[745]; }
[ForceInline] public float4 characterLightBounds() { return gLights[746]; }

// The display map (display_map_ps).

/// CBCommon 45..47: the chromatic aberration's weights for the scene and its half and
/// full taps (xyz), its strength (45.w) and the falloff's start (46.w).
[ForceInline] public float3 aberrationWeights(uint tap) { return gCommon[45 + tap].xyz; }
[ForceInline] public float aberration() { return gCommon[45].w; }
[ForceInline] public float aberrationFalloffStart() { return gCommon[46].w; }
/// CBCommon 1: how much of itself the scene keeps under its bloom (z), and the dither's
/// amount in 255ths (w).
[ForceInline] public float bloomPreserve() { return gCommon[1].z; }
[ForceInline] public float ditherAmount() { return gCommon[1].w; }
/// CBOther 1..3: the white level (1.w) and the vignette: its centre (2.xy), scale (2.z)
/// by the aspect (1.yz), power (2.w) and colour (3.xyz).
[ForceInline] public float whiteLevel() { return gOther[1].w; }
[ForceInline] public float2 vignetteCenter() { return gOther[2].xy; }
[ForceInline] public float vignetteScale() { return gOther[2].z; }
[ForceInline] public float2 vignetteAspect() { return gOther[1].yz; }
[ForceInline] public float vignettePower() { return gOther[2].w; }
[ForceInline] public float3 vignetteColor() { return gOther[3].xyz; }

// The colour table (build_clut).

/// CBOther 0's z: how far the grade goes from one look to the other.
[ForceInline] public float gradeBlend() { return gOther[0].z; }
/// CBOther 18..20: the colour blindness's simulation; CBCommon 1.w its strength.
[ForceInline] public float3x4 colorBlindSimulation() { return float3x4(gOther[18], gOther[19], gOther[20]); }
[ForceInline] public float colorBlindStrength() { return gCommon[1].w; }
/// CBCommon 1: the tone curve's knee (x) and hue preservation (y), and the brightness (z).
[ForceInline] public float toneKnee() { return gCommon[1].x; }
[ForceInline] public float toneHuePreserve() { return gCommon[1].y; }
[ForceInline] public float clutBrightness() { return gCommon[1].z; }
/// CBCommon 0's w [inferred]: the display's gamma is 2 less it.
[ForceInline] public float gammaOffset() { return gCommon[0].w; }
/// CBCommon 79's x: the slice the engine draws, its own row, which the game's program
/// leaves unread.
[ForceInline] public uint clutSlice() { return uint(gCommon[79].x); }
} // namespace diablo4::frame
