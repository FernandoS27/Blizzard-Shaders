// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The tail the forward programs share (V3): the soft edges against the scene's depth, the
// effects' fog, and the exposure's alpha; then what the VFX uber's forward particles and
// trails share before it, their recolour. A forward graph returns one colour and alpha, which
// the pass's blend lays over the scene (roots/vfx/particle_ps.slang).

#include "prelude.slangh"

namespace diablo4::forward
{
/// log2(e), negated: the fog's transmittance is exp2 of it times the optical depth.
public static const float kNegLog2E = -1.442695;

/// The scene's view-space z under pixel @p pixel: the scene's depth (pass texture 39, through
/// the pass's sampler 4) unprojected as the frame's lights do.
public float sceneViewZ(float2 pixel)
{
    float2 uv = scene::screenFromPixel(pixel);
    float depth = pass39.SampleLevel(passSampler4, uv, 0.0).x;
    float4 r49 = scene::unprojectA(), r50 = scene::unprojectB();
    return (-r49.x - r50.y * depth) / (r50.x * depth + r49.y);
}

/// How far the scene lies behind a surface at view-space z @p viewZ, at pixel @p pixel.
public float depthGap(float viewZ, float2 pixel) { return viewZ - sceneViewZ(pixel); }

/// A soft edge over the depth gap: 0 where the effect meets the scene, 1 from @p distance on.
public float softFade(float gap, float distance) { return saturate(gap * (1.0 / distance)); }

/// The fog's colour along the ray to view-space point @p viewPos, @p distance into the fog
/// (FOG0): the near colour toward the far by a smoothstep over the fog's range, then toward
/// the sun's colour as the ray looks into the sun, as much as the sun stands up.
public float3 fogColor(float distance, float3 viewPos)
{
    float t = saturate(distance / (scene::fogRange() + kFloatEpsilon));
    float3 color = (scene::fogFarColor() - scene::fogNearColor()) * smoothCurve(t) + scene::fogNearColor();
    float invLen = rsqrt(dot(viewPos, viewPos));
    float3 sun = scene::fogSunDirection();
    float up = saturate(dot(float3(0.0, 0.0, 1.0), sun));
    float glow = 1.0;
    if (abs(scene::fogSunPower()) > kFloatEpsilon)
        glow = powExp2(saturate(dot(-(viewPos * invLen), sun)), scene::fogSunPower());
    return (scene::fogSunColor() - color) * (glow * up) + color;
}

/// How much of a colour the fog lets through, @p distance into it at the vertex's @p density.
public float fogTransmittance(float distance, float density)
{
    return exp2(((density * kNegLog2E) * distance) * scene::vfxFogDensity());
}

/// @p color seen through the fog.
public float3 fogged(float3 color, float distance, float density, float3 viewPos)
{
    float transmittance = fogTransmittance(distance, density);
    return fogColor(distance, viewPos) * (1.0 - transmittance) + color * transmittance;
}

/// @p color seen through the fog and a volume the vertex lit (in-scatter xyz, transmittance w):
/// the fog takes the volume's share of what it hides.
public float3 foggedVolume(float3 color, float distance, float density, float3 viewPos, float4 volume)
{
    float hidden = (1.0 - fogTransmittance(distance, density)) * volume.w;
    return (hidden * fogColor(distance, viewPos) + volume.xyz) + (volume.w - hidden) * color;
}

/// The alpha the view's exposure keeps: Low EV Alpha at an eighth or under, High EV Alpha at
/// two or over (exposureLevel).
public float exposureAlpha(float exposure)
{
    return (mat(HighEVAlpha) - mat(LowEVAlpha)) * exposureLevel(exposure) + mat(LowEVAlpha);
}

/// The alpha under its threshold, 0.
public float thresholded(float alpha) { return (alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0) * alpha; }

// ---- The VFX uber's forward particles and trails (graphs/vfx/particle.slang, trail.slang).

/// The uber's recolour of @p color: saturation and intensity, the armour dye's ramp laid
/// along @p dyeT (where the material inherits it), and the damage ramp over saturation and
/// value.
public float3 uberRecolor(float3 color, float dyeT)
{
    float luma = lumaRec709(color);
    float3 base = saturate(saturate((color - luma) * mat(ColorSaturation) + luma) * mat(ColorIntensity));
    uint ramp = uint(min(max(mat(VFXDyeGradient), 0.0), 1.0) + vfx::kDyeRampBase) * 3u;
    float3 dyed;
    if (dyeT > 0.5)
        dyed = (actor::dyeRamp(ramp + 2u).xyz - actor::dyeRamp(ramp + 1u).xyz) * toSigned(dyeT) + actor::dyeRamp(ramp + 1u).xyz;
    else
        dyed = (actor::dyeRamp(ramp + 1u).xyz - actor::dyeRamp(ramp).xyz) * (dyeT * 2.0) + actor::dyeRamp(ramp).xyz;
    float dyeLuma = lumaRec709(dyed);
    float3 tinted = ((mat(VFXDyeColorSaturation) * (mat(VFXDyeColorIntensity) * dyed - dyeLuma) + dyeLuma) - base) *
                    ceil(dyeLuma) + base;
    base = matOn(InheritArmorDyeColor) ? tinted : base;
    float3 hsv = rgbToHsv(base);
    float4 remap = sampleMapWith(vfx::damageRampMap, rampSampler, float2(hsv.y, hsv.z));
    return matOn(EnableDamageRemap) ? (remap.xyz - base) * remap.w + base : base;
}

/// The uber's dissolve keep, 0..1: the dissolve @p amount against the map's @p value raised to
/// Alpha Dissolve Power Max, sharpened by the harshness.
public float uberDissolve(float amount, float value)
{
    float ramp = amount * (1.0 / mat(AlphaDissolveHarshness) + 1.0) - 1.0;
    return saturate(mat(AlphaDissolveHarshness) * (ramp + saturate(powExp2(value, mat(AlphaDissolvePowerMax)))));
}

/// The dissolve's amount the vertex carries, faded where Use Alpha 2 Soft Distance is on
/// over Alpha 2 Soft Distance of depth gap @p gap.
public float uberDissolveAmount(float amount, float gap)
{
    return matOn(UseAlpha2SoftDistance) ? softFade(gap, mat(Alpha2SoftDistance)) * amount : amount;
}
} // namespace diablo4::forward
