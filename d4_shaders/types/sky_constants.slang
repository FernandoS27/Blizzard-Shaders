// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// CBStatic's sky rows (V5 round 4, fork K): the atmosphere the sky programs scatter the sun
// through, its stars, and the clouds' weather and ambient. Sky_FillAtmosphereBlock_q writes rows
// 58..71 (D4_VFX_PLAN.md, V5 round 4); rows 53 and 85..87 are [inferred].

#include "prelude.slangh"

namespace diablo4::scene
{
/// Row 53's x: how overcast the weather is, 0..1, which the clouds' gammas follow [inferred:
/// the clouds' parameters name it; the only writer found puts the minimap's noise shift there].
[ForceInline] public float overcast() { return gStatic[53].x; }

/// Row 58's x and y: the sun's glow in the sky, saturate(x cos + y) squared about the sun; its
/// w, the Henyey-Greenstein phase's scale, (1 - g^2) / (4 pi).
[ForceInline] public float2 sunGlowRamp() { return gStatic[58].xy; }
[ForceInline] public float miePhaseScale() { return gStatic[58].w; }

/// Rows 59 and 60: the Rayleigh (59.xyz) and Mie (60.xyz) shares of the air's scattering, each
/// over their sum, and the Mie phase's base, (59.w cos + 60.w) to the -1.5 (-2g and 1 + g^2).
[ForceInline] public float3 rayleighShare() { return gStatic[59].xyz; }
[ForceInline] public float3 mieShare() { return gStatic[60].xyz; }
[ForceInline] public float miePhaseSlope() { return gStatic[59].w; }
[ForceInline] public float miePhaseBase() { return gStatic[60].w; }

/// Row 61: the planet's radius (x), the atmosphere's radius squared (y), and that less the
/// planet's radius squared (w).
[ForceInline] public float planetRadius() { return gStatic[61].x; }
[ForceInline] public float atmosphereRadiusSq() { return gStatic[61].y; }
[ForceInline] public float atmosphereShellSq() { return gStatic[61].w; }

/// Row 61's z: the share of a sky program's colour it lays in the lit stage's third target,
/// the rest in the first [inferred: its weather field is unnamed].
[ForceInline] public float skyEmissionShare() { return gStatic[61].z; }

/// Row 62's xyz: the fog's colour, linear, times the sun's intensity, which the sky turns to under
/// the horizon's height.
[ForceInline] public float3 horizonFog() { return gStatic[62].xyz; }

/// Row 63: the air's extinction, negated (exp(63.xyz d) is what d of air lets through), and
/// how far the horizon's colour covers the sky (w).
[ForceInline] public float3 skyExtinction() { return gStatic[63].xyz; }
[ForceInline] public float horizonStrength() { return gStatic[63].w; }

/// Rows 64 and 65: the tint of the Rayleigh and of the Mie light.
[ForceInline] public float3 rayleighTint() { return gStatic[64].xyz; }
[ForceInline] public float3 mieTint() { return gStatic[65].xyz; }

/// Row 66: the sines of the angle under the horizon at which the sky fades out (x), of the
/// angle the horizon's colour covers (y) and of how far the sky's centre drops (w); and the
/// samples along each ray (z, as an integer).
[ForceInline] public float horizonFadeDepth() { return gStatic[66].x; }
[ForceInline] public float horizonHeight() { return gStatic[66].y; }
[ForceInline] public int skySampleCount() { return int(gStatic[66].z); }
[ForceInline] public float skyCenterDrop() { return gStatic[66].w; }

/// Row 69's xyz: the sun's direction as the sky scatters it, row 68's unless the weather moves
/// the sun's disc.
[ForceInline] public float3 skySunDirection() { return gStatic[69].xyz; }

/// Row 70: the stars' colour (xyz) and brightness (w).
[ForceInline] public float3 starColor() { return gStatic[70].xyz; }
[ForceInline] public float starBrightness() { return gStatic[70].w; }

/// Row 71: the hash under which a cell holds no star (x), the cells across a cube face (y),
/// how sharply a star falls off from its cell's centre (z), and the scale of the cell's hash
/// seed (w).
[ForceInline] public float starThreshold() { return gStatic[71].x; }
[ForceInline] public float starCells() { return gStatic[71].y; }
[ForceInline] public float starSharpness() { return gStatic[71].z; }
[ForceInline] public float starSeedScale() { return gStatic[71].w; }

/// Rows 85..87: the sky's order-1 SH ambient, a row per colour channel, which the clouds take
/// their ambient from.
[ForceInline] public float4 skyAmbientSh(int channel) { return gStatic[85 + channel]; }
} // namespace diablo4::scene
