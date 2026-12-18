// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The fog actors (V5 round 3, fork G): `actor_transparent_fogEXT`, its `_noShadows` and
// `actor_transparent_fogDUN`. A fog card's colour, the brighter of its albedo and its gradient
// map's, lit as a dielectric by the simple light with every light dimmed by the dimming lights
// (simplelight::shadeDimmed); faded where it meets the scene; under the fog volumes. Root:
// roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_flipbook";

/// How far into the scene a fog card fades in (its 1 / 0.65 folds to 1.5384616).
static const float kFogSoftDistance = 0.65;

/// Where a fog card keeps its maps' UVs.
public struct VfxFogUvs
{
    [ForceInline] public static float2 albedo(Interpolants i) { return i.texcoord7().xy; }
    [ForceInline] public static float2 gradient(Interpolants i) { return i.texcoord7().zw; }
};

/// The fog actor: shadows @p L; where @p kSunlit (`fogEXT`), its colour by the sun's strength up
/// to Value; where @p kEnvFade (`fogEXT` with shadows), its alpha also faded over Env Soft Alpha
/// Distance to Env Soft Alpha Power.
public struct VfxActorFog<L : IVfxSimpleShadows, let kSunlit : bool, let kEnvFade : bool> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float4 gradient = sampleMap(vfx::colorMap, VfxFogUvs.gradient(i));
        float4 card = sampleMap(albedo, VfxFogUvs.albedo(i));
        float3 P = i.viewPosition();
        float gap = forward::depthGap(P.z, i.position().xy);
        float alpha = (((gradient.w * i.color0().w) * card.w) * mat(AlphaBrightnessGlobal)) * forward::softFade(gap, kFogSoftDistance);
        alpha = kEnvFade ? alpha * powExp2(forward::softFade(gap, mat(EnvSoftAlphaDistance)), mat(EnvSoftAlphaPower)) : alpha;
        float3 color = max(card.xyz, gradient.xyz);
        color = kSunlit ? min(max(scene::sunStrength(), 0.0), mat(Value)) * color : color;

        float3 lit = simplelight::shadeDimmed(P, normalize(i.viewNormal()), saturate(color), L.shadows(P));
        // The fog volumes read through the pass's first sampler, their far depth its second.
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                             passSampler2),
                      alpha);
    }
};
