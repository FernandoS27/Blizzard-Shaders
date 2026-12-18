// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The world boss's starry water (V5 round 3, fork L6), `worldBoss_abyssLord_spawnpool_DELETE_
// starswater`: a front of the lit transparent surface (graphs/vfx/actor_transparent.slang) lit by
// fork L1's VfxLitDimmedRough. A fully rough dielectric on its normal map, coloured by the
// spawn crack's rim colour (graphs/vfx/world_boss_lit.slang) by Emissive through a fresnel whose
// normal is left unconnected; its alpha the soft edges and the dissolve.

#include "prelude.slangh"
__include "graphs/vfx/actor_transparent_folded";

/// The rim's colour, by the fresnel and Emissive (the spawn crack's).
static const float3 kStarsRimColor = float3(0.113921, 0.157281, 0.035614);
/// The fresnel's normal: unconnected, so the fresnel sees the view across it.
static const float3 kStarsFresnelNormal = float3(0.0, 0.0, 0.0);

/// Where the starry water's vertex program leaves its UVs: the normal map's and the dissolve's.
public struct VfxStarsWaterUvs
{
    [ForceInline] public static float2 normal(Interpolants i) { return i.texcoord7().xy; }
    [ForceInline] public static float2 dissolve(Interpolants i) { return i.texcoord7().zw; }
};

/// The starry water's surface: the rim colour by Emissive by the fresnel (its power Fresnel Power
/// Color, slope Fresnel Slope Color, two-sided by Fresnel Double Sided, inverted by Fresnel
/// Inverse Color); its alpha the soft edge (Alpha Soft Distance, inverted by Invert Soft Alpha)
/// by the dissolve (Alpha Dissolve), faded out (Alpha Soft Fade Out Distance) where Use Alpha
/// Soft Fade Out Distance, doubled off one by Alpha Brightness Global.
public struct VfxLitFrontStarsWater : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float soft = forward::softFade(gap, mat(AlphaSoftDistance));
        float dissolve = sampleMap(vfx::crackDissolveMap, VfxStarsWaterUvs.dissolve(i)).x;
        float facing = dot(normalize(normalize(-i.viewPosition())), kStarsFresnelNormal);
        float twoSided = matOff(FresnelDoubleSided) ? 0.0 : 1.0;
        float rim = saturate(powExp2((1.0 - facing) - (abs(facing) - facing) * twoSided, mat(FresnelPowerColor)) *
                             mat(FresnelSlopeColor));
        rim = invertBy(rim, asSwitch(mat(FresnelInverseColor)));
        float shaped = (matOn(InvertSoftAlpha) ? 1.0 - soft : soft) *
                       saturate((mat(AlphaDissolve) * 2.0 - 1.0) + dissolve);
        float fadedOut = (1.0 - forward::softFade(gap, mat(AlphaSoftFadeOutDistance))) * shaped;
        shaped = matOn(UseAlphaSoftFadeOutDistance) ? fadedOut : shaped;

        VfxLitSurface s;
        s.albedo = saturate((mat(Emissive) * kStarsRimColor) * rim);
        s.normal = tangentToView(unpackNormal(sampleMap(vfx::normalMap, VfxStarsWaterUvs.normal(i)).xy), i);
        s.roughness = 1.0;
        s.metal = 0.0;
        s.ao = 1.0;
        s.emission = 0.0;
        s.alpha = saturate((1.0 - shaped * 2.0) * mat(AlphaBrightnessGlobal));
        return s;
    }
};
