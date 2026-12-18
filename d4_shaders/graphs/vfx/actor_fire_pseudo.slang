// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// A body burning away (V5 round 5, fork T2): `death_damageType_firePseudo_hell`, the PBR maps
// of graphs/vfx/actor_transparent.slang eaten by a noise raised to the dissolve's powers: what
// the noise and the dissolve leave under a cap at the edge's power glows in the dissolve's
// gradient; under it at the bleed's it is ash, the albedo's dull grey, smooth; under it at
// Alpha Dissolve Power Max it is gone. The actor's hit flash tints and lights it by the vertex
// normal's facing, and it dithers out by the vertex fade. Lit as skin
// (nodes/vfx/actor_lighting_wrapped.slang), without fog.

#include "prelude.slangh"
__include "graphs/vfx/actor_transparent_env";

// The dissolve's UV pair, counted from TEXCOORD7's xy (the noise's is D4_FWD_PAIR_noise).
#ifndef D4_FWD_PAIR_dissolve
#define D4_FWD_PAIR_dissolve 0
#endif

namespace diablo4::firepseudo
{
/// The noise plus the dissolve is whole above this; the dissolve is held under it.
static const float kWholeCap = 0.99;
/// The luma the ash is the albedo's, and how dark it is.
static const float3 kAshLuma = float3(0.212, 0.715, 0.072);
static const float kAshDarkness = 0.05;

/// Whether the noise at power @p power, over the dissolve @p cut, is whole: above the cap.
bool whole(float noise, float power, float cut) { return powExp2(noise, power) + cut > kWholeCap; }
} // namespace diablo4::firepseudo

/// `death_damageType_firePseudo_hell`'s surface.
public struct VfxLitFrontFirePseudo : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        VfxLitMaps m = VfxLitMaps(i);
        float power = mat(AlphaDissolvePowerMax) * mat(AlphaDissolveBlend);
        float dissolve = sampleMap(vfx::dissolveMap, VfxLitSurfaceUvs.at(i, D4_FWD_PAIR_dissolve)).x;
        float noise = sampleMapWith(vfx::fireNoiseMap, vfxNoiseSampler, VfxLitSurfaceUvs.noise(i)).x;
        float cut = min(max(dissolve, 0.0), firepseudo::kWholeCap);
        float edge = firepseudo::whole(noise, power * mat(ColorDissolvePowerOffsetMultiplierEdge), cut) ? 0.0 : 1.0;
        float unbled = firepseudo::whole(noise, mat(ColorDissolvePowerOffsetMultiplierEdgeBleed) * power, cut) ? 1.0 : 0.0;
        float alive = firepseudo::whole(noise, power, cut) ? 1.0 : 0.0;
        float facing = abs(dot(normalize(-i.viewPosition()), VfxLitSurfaceLayout.vertexNormal(i)));
        float flashAdd = saturate(powExp2(facing, mat(HitflashAddPower)));
        float flashMult = saturate(powExp2(facing, mat(HitflashMultPower)));

        float3 ash = lerp(m.base.rgb, dot(m.base.rgb, firepseudo::kAshLuma) * firepseudo::kAshDarkness, 1.0 - unbled);
        float3 gradient = sampleMap(vfx::gradientMap, float2(dissolve, mat(ColorGradientV))).rgb;
        float3 color = lerp(ash, gradient * mat(ColorIntensity), edge);
        float3 flash = actor::hitFlashColor() * (1.0 - flashAdd);
        float3 tint = saturate(actor::hitFlashTint() + flashMult);
        float glow = saturate(dot(flash, firepseudo::kAshLuma) + saturate(m.glow + edge) * mat(EmissiveMultiplier));
        if (!fadeKept(i))
            discard;

        VfxLitSurface s = m.surface(tint * color + flash, unbled);
        s.emission = s.albedo * glow;
        s.alpha = alive * m.base.a;
        return s;
    }
};

/// The light of skin: actorlight's, wrapped, its dielectric skin's.
public struct VfxLitWrapped : IVfxLitLight
{
    public static float3 shade(VfxLitSurface s, float3 P, float3 N)
    {
        pixellight::Pixel px = wraplight::pixel(P, N, normalize(-P), s.albedo, s.metal, s.roughness);
        return wraplight::shade(px, s.ao, s.emission, passSampler3);
    }
};
