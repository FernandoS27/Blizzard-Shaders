// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The colour an opaque surface lays over itself in a later pass: the legendary fish's glitter
// (`prop_def_gbuff_legendaryFish`), the mount's inner glow (`mount_opaque_pbr_glass`) and the
// cinematics' glowing eyes (`IGC_emissive_eyeControl`, `_basic`). Fronts on
// graphs/vfx/actor_transparent.slang's VfxActorTransparent: fully rough dielectrics of one colour
// on the vertex normal, glowing in it (vfxLitFlat, graphs/vfx/actor_transparent_igc.slang), lit
// by VfxLitDimmedRoughGlowing. Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"
__include "graphs/vfx/actor_transparent_igc";

/// The fish's glitter: how many times its mask and its twinkle repeat over a unit of the world,
/// and how far the twinkle drifts a second.
static const float kGlitterMaskTiling = 0.3;
static const float kGlitterTiling = 3.0;
static const float kGlitterDrift = 0.2;
/// How brightly it glows, and the power its mask is sharpened to.
static const float kGlitterGlow = 50.0;
static const float kGlitterSharpness = 1.5;
/// Its rim, which it leaves bare: the material fresnel's power.
static const float kGlitterRimPower = 0.6;

/// The mount's glow is wrapped five times around its bounds and five times down them, the angle
/// (atan2, a turn 2 pi) to those five turns.
static const float kInnerGlowTiling = 5.0;
static const float kInnerGlowTurns = 0.7957747;   // formula: 5 / 2 pi
static const float kInnerGlowHalfTurn = 2.5;      // formula: 5 / 2
/// It rises and falls by this at half the time's pace, and its map is raised to this power.
static const float kInnerGlowSway = 0.04;
static const float kInnerGlowSharpness = 2.5;

/// `prop_def_gbuff_legendaryFish`: the glitter over the world's plane. A noise masks it, and picks
/// its colour along the ramp; a second one, drifting, twinkles in it, brighter as the view's
/// exposure falls. It fades toward the rim; Enable Glittering is its alpha.
public struct VfxLitFrontFishGlitter : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        float3 world = worldPosition(i);
        // The game normalizes the unit view direction once more.
        float facing = dot(normalize(normalize(-i.viewPosition())), normalize(VfxLitSurfaceLayout.vertexNormal(i)));
        float rim = actor::fresnel(facing, mat(FresnelDoubleSided), kGlitterRimPower, 2.0);
        float mask = sampleMap(vfx::glitterMaskMap, world.xy * kGlitterMaskTiling).x;
        float twinkle = sampleMap(vfx::glitterMap, scene::time() * kGlitterDrift + world.xy * kGlitterTiling).x;
        float glow = (twinkle * kGlitterGlow) * inverseExposure();
        float alpha = (((1.0 - rim) * 2.0) * powExp2(mask, kGlitterSharpness)) * mat(EnableGlittering);
        return vfxLitFlat(i, sampleMap(vfx::gradientMap, float2(mask, mask)).rgb, glow, alpha);
    }
};

/// `mount_opaque_pbr_glass`: Color Internal Glow by a map wrapped around the mount's bounds, which
/// sways up and down it; Intensity Internal Glow, fading to the silhouette by Fade Internal Glow's
/// power, is both its glow and its alpha.
public struct VfxLitFrontInnerGlow : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        float sway = sin(scene::time() * 0.5) * kInnerGlowSway;
        float3 at = boundsUvw(VfxLitSurfaceLayout.objectPosition(i).xyz);
        float2 uv = float2(atan2(toSigned(at.y), toSigned(at.x)) * kInnerGlowTurns + kInnerGlowHalfTurn,
                           ((sway + 1.0) - at.z) * kInnerGlowTiling);
        float facing = abs(dot(VfxLitSurfaceLayout.vertexNormal(i), normalize(-i.viewPosition())));
        float glow = powExp2(facing, mat(FadeInternalGlow)) * mat(IntensityInternalGlow);
        float3 color = powExp2(sampleMap(vfx::innerGlowMap, uv).x, kInnerGlowSharpness) * mat(ColorInternalGlow).rgb;
        return vfxLitFlat(i, color, glow, glow);
    }
};

/// Where the eyes' programs read their masks: the first two on TEXCOORD7, the third on 8.
public struct VfxEyeGlowUvs
{
    [ForceInline] public static float2 mask1(Interpolants i) { return i.texcoord7().xy; }
    [ForceInline] public static float2 mask2(Interpolants i) { return i.texcoord7().zw; }
    [ForceInline] public static float2 mask3(Interpolants i) { return i.texcoord8().xy; }
};

/// `IGC_emissive_eyeControl` (where @p Third) and `_basic`: Emissive Color by the square root of
/// the first mask, the second, the third where it has one, and Emissive: both its glow and its
/// alpha.
public struct VfxLitFrontEyeGlow<let Third : bool> : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        float glow = powExp2(sampleMap(vfx::eyeGlowMask1, VfxEyeGlowUvs.mask1(i)).x, 0.5) *
                     sampleMap(vfx::eyeGlowMask2, VfxEyeGlowUvs.mask2(i)).x;
        if (Third)
            glow = glow * sampleMap(vfx::eyeGlowMask3, VfxEyeGlowUvs.mask3(i)).x;
        glow = glow * mat(Emissive);
        return vfxLitFlat(i, mat(EmissiveColor).rgb, glow, glow);
    }
};
