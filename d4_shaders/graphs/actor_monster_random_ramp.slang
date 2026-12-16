// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `monster_opaque_randomVariation`: the monster's dissolve surface, its colour the ramp
// (texture 89) at the albedo's red along the row the actor's random value picks; no
// dither, and an alpha of its own three masks.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and a mask in TEXCOORD12, AO and a mask in 13, the normal and the emissive map
/// in 14, the emissive colour and the alpha's base in 15; the albedo on the first UV.
public struct MonsterLayoutRandomRamp : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.metal = i.texcoord12().xy;
        u.ao = i.texcoord13().xy;
        u.normal = i.texcoord14().xy;
        u.emissive = i.texcoord14().zw;
        u.emissiveColor = i.texcoord15().xy;
        u.albedo = i.texcoord8().xy;
        return u;
    }
};

public struct MonsterRandomRamp : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = MonsterLayoutRandomRamp.uvs(i);
        MonsterOpaqueFront f = monsterFrontWith<MonsterFrontPlain>(i, uv);
        float2 uv0 = i.texcoord8().xy;

        float glow = d4ActorRimGlow(normalize(f.nv), f.height);
        float4 over = d4ActorOverrideColor();
        float3 ramp = d4SampleWith(tex89, rampSampler, float2(d4Sample(albedo, uv.albedo).x, d4FrostScroll())).xyz;
        float3 color = lerp(ramp, f.emColor, f.emLerp);
        color = lerp(color, mat(BloodColor).xyz, f.blood);
        color = lerp(color, over.xyz, over.w * glow);
        color = monsterFlashWet(f, color, i);
        color = d4Frosted(color, f.frost);
        float3 highlight = d4ActorHighlight(f.gDotV);
        float roughWet = d4BloodiedRoughness(d4Sample(roughness, uv0).x, f.blood) * d4WetRoughness(f.metalness, f.wet);

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, f.death, highlight);
        s.roughness = d4FrostedRoughness(roughWet, f.frost);
        s.metal = d4FrostedMetal(f.metalness, f.frost);
        s.ao = mat(AOMultiplier) * f.ao;
        s.viewNormal = mul(f.nf, f.tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (f.proximity * f.flashBoosted + glow) +
                             ((mat(EmissiveTextureMultiplier) * (f.mask + f.emMap)) * mat(EmissiveMultiplier)) *
                                 d4BloodEmissionScale(f.blood)) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = true;
        s.alpha = saturate(d4Sample(tex14, i.texcoord15().zw).x +
                           d4Sample(tex16, i.texcoord12().zw).x * d4Sample(tex19, i.texcoord13().zw).x);
        return s;
    }
};
