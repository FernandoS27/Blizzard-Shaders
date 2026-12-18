// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// What the VFX uber's graphs share in every pass (graphs/vfx/): its recolour, in the steps
// its graphs take (the grade, the armour dye's tint, the damage remap), and its dissolve.

#include "prelude.slangh"

namespace diablo4::vfx
{
/// The goop's roughness: the rope's and the particles'.
public static const float kGoopRoughness = 0.3;

/// @p color's saturation and intensity (Color Saturation, Color Intensity).
public float3 grade(float3 color)
{
    float luma = lumaRec709(color);
    return saturate(saturate((color - luma) * mat(ColorSaturation) + luma) * mat(ColorIntensity));
}

/// The first row of the armour dye's ramp (8 or 9, by VFX Dye Gradient).
public uint dyeRampRow() { return uint(min(max(mat(VFXDyeGradient), 0.0), 1.0) + kDyeRampBase) * 3u; }

/// The dye ramp's colour at @p t: its first colour toward its second over the first half,
/// the second toward its third over the rest.
public float3 dyeAlong(float t)
{
    uint ramp = dyeRampRow();
    if (t > 0.5)
        return (actor::dyeRamp(ramp + 2u).xyz - actor::dyeRamp(ramp + 1u).xyz) * toSigned(t) + actor::dyeRamp(ramp + 1u).xyz;
    return (actor::dyeRamp(ramp + 1u).xyz - actor::dyeRamp(ramp).xyz) * (t * 2.0) + actor::dyeRamp(ramp).xyz;
}

/// @p base toward the dye @p dyed, by VFX Dye Color Saturation and Intensity, where the
/// material inherits the armour's dye.
public float3 dyeTint(float3 base, float3 dyed)
{
    float dyeLuma = lumaRec709(dyed);
    float3 tinted = ((mat(VFXDyeColorSaturation) * (mat(VFXDyeColorIntensity) * dyed - dyeLuma) + dyeLuma) - base) *
                    ceil(dyeLuma) + base;
    return matOn(InheritArmorDyeColor) ? tinted : base;
}

/// The damage ramp over @p base's saturation and value, where Enable Damage Remap is on.
public float3 damageRemap(float3 base)
{
    float3 hsv = rgbToHsv(base);
    float4 remap = sampleMapWith(damageRampMap, rampSampler, float2(hsv.y, hsv.z));
    return matOn(EnableDamageRemap) ? (remap.xyz - base) * remap.w + base : base;
}

/// The uber's recolour of @p color: graded, tinted by the dye ramp at @p dyeT, remapped.
public float3 uberRecolor(float3 color, float dyeT) { return damageRemap(dyeTint(grade(color), dyeAlong(dyeT))); }

/// The uber's recolour with the dye ramp's first colour alone (the goop's, the motion-blurred
/// trail's).
public float3 uberRecolorFirstDye(float3 color)
{
    return damageRemap(dyeTint(grade(color), actor::dyeRamp(dyeRampRow()).xyz));
}

/// Tangent-space normal @p n scaled by Normal Intensity about +z.
public float3 normalIntensity(float3 n)
{
    return float3(n.x * mat(NormalIntensity), n.y * mat(NormalIntensity), (n.z - 1.0) * mat(NormalIntensity) + 1.0);
}

/// The uber's dissolve keep, 0..1: the dissolve @p amount against the map's @p value raised to
/// Alpha Dissolve Power Max, sharpened by the harshness.
public float uberDissolve(float amount, float value)
{
    float ramp = amount * (1.0 / mat(AlphaDissolveHarshness) + 1.0) - 1.0;
    return saturate(mat(AlphaDissolveHarshness) * (ramp + saturate(powExp2(value, mat(AlphaDissolvePowerMax)))));
}
} // namespace diablo4::vfx
