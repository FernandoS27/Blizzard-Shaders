// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `monster_opaque_randomVariation`: the monster's dissolve surface, its colour the ramp
// (texture 89) at the albedo's red along the row the actor's random value picks; no
// dither, and an alpha of its own three masks.

#include "prelude.slangh"

/// Metal and a mask in TEXCOORD12, AO and a mask in 13, the normal and the emissive map
/// in 14, the emissive colour and the alpha's base in 15; the albedo on the first UV.
public struct MonsterLayoutRandomRamp : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.maps.metal = i.texcoord12().xy;
        u.maps.ao = i.texcoord13().xy;
        split(i.texcoord14(), u.maps.normal, u.maps.emissive);
        u.maps.emissiveColor = i.texcoord15().xy;
        u.maps.albedo = i.texcoord8().xy;
        return u;
    }
};

struct MonsterRandomRampUvs
{
    float2 rampOpacityMask, rampOpacityNoise, rampOpacity;
    [ForceInline] __init(Interpolants i)
    {
        rampOpacityMask = i.texcoord12().zw;
        rampOpacityNoise = i.texcoord13().zw;
        rampOpacity = i.texcoord15().zw;
    }
};

public struct MonsterRandomRamp : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterRandomRampUvs uvs = MonsterRandomRampUvs(i);
        MonsterUvs uv = MonsterLayoutRandomRamp.uvs(i);
        MonsterOpaqueFront f = monsterFrontWith<MonsterFrontPlain>(i, uv);
        actor::Pixel px = actor::Pixel(i);

        actor::Rim rim = actor::Rim(actor::rimGlow(normalize(f.viewNormal), f.height));
        float3 ramp = sampleMapWith(actor::colorRampMap, rampSampler, float2(sampleMap(albedo, uv.maps.albedo).x, actor::frostScroll())).xyz;
        float3 color = lerp(ramp, f.emColor, f.emLerp);
        color = f.blood.albedo(color);
        color = rim.over(color);
        color = monsterFlashWet(f, color, i);
        color = f.frost.albedo(color);
        float3 highlight = actor::highlight(f.gDotV);
        float roughWet = f.blood.roughness(sampleMap(roughness, px.uv0.xy).x) * f.wet.smoothing(f.metalness);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, f.death, highlight);
        s.roughness = f.frost.roughness(roughWet);
        s.metal = f.frost.metal(f.metalness);
        s.ao = mat(AOMultiplier) * f.ao;
        s.viewNormal = mul(f.frostNormal, f.tbn);
        s.emission = actor::emitted(highlight, (f.proximity * f.flashBoosted + rim.glow) +
                                    ((mat(EmissiveTextureMultiplier) * (f.mask + f.emMap)) * mat(EmissiveMultiplier)) *
                                    f.blood.emissionScale());
        s.visible = true;
        s.alpha = saturate(sampleMap(actor::rampOpacityMap, uvs.rampOpacity).x +
                           sampleMap(actor::rampOpacityMaskMap, uvs.rampOpacityMask).x * sampleMap(actor::rampOpacityNoiseMap, uvs.rampOpacityNoise).x);
        return s;
    }
};
