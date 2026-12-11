// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The monsters' iridescent surface (`monster_opaque_iridescent` and its alpha test):
// the dissolve's surface with a ramp, read by the view's fresnel, laid over the albedo
// where a mask allows, and the metal taken away by that fresnel.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and albedo in TEXCOORD12, AO and the normal in 13, the emissive map and colour
/// in 14; the iridescence mask in 15.
public struct MonsterLayoutIridescent : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.metal = i.texcoord12().xy;
        u.albedo = i.texcoord12().zw;
        u.ao = i.texcoord13().xy;
        u.normal = i.texcoord13().zw;
        u.emissive = i.texcoord14().xy;
        u.emissiveColor = i.texcoord14().zw;
        float4 obj = i.texcoord7();
        u.dissolveNoise = float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2));
        u.dissolveSwipe = u.dissolveNoise;
        return u;
    }
};

public struct MonsterIridescent<L : IMonsterLayout, O : IMonsterOpacity> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = L.uvs(i);
        MonsterOpaqueFront f = monsterOpaqueFront(i, uv);
        float2 uv0 = i.texcoord8().xy;

        // The ramp's coordinate: the view on the unnormalised geometric normal.
        float irid = saturate(exp2(log2(dot(f.vd, i.viewNormal())) * mat(FresnelPower)));
        float metalMap = d4Sample(metal, uv.metal).x * (1.0 - irid);
        f.metalness = metalMap - metalMap * f.blood;

        float glow = d4ActorRimGlow(normalize(f.nv), f.height);
        float4 over = d4ActorOverrideColor();
        float3 color = lerp(d4Sample(albedo, uv.albedo).xyz, f.emColor, f.emLerp);
        float irMask = saturate((mat(IridescentStrenght) * irid) * d4Sample(tex108, i.texcoord15().xy).x);
        color = lerp(color, d4SampleWith(tex11, rampSampler, float2(irid, 0.125)).xyz, irMask);
        color = lerp(color, mat(BloodColor).xyz, f.blood);
        color = lerp(color, over.xyz, over.w * glow);
        // The flash and the vertex colour; no wet darkening.
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * f.tintWeight + 1.0) * color;
        color = f.proximity * ((tinted - color) + (f.flashColor - tinted) * saturate(f.flashBoosted)) + color;
        if (mat(UseVertexColor) > 0.5)
            color = color * (mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0);
        color = lerp(color, float3(0.267358005, 0.363604009, 0.388909996), f.frost);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - f.gDotV) * mat(ChrHighlightFresnelPower));
        float roughWet = lerp(d4Sample(roughness, uv0).x, 0.100000001, f.blood) *
                         (f.wet * (f.metalness * 0.180000007 - 0.600000024) + 1.0);
        float metalSat = saturate(f.metalness * 1.20000005);

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, f.death));
        s.roughness = lerp(roughWet, 0.800000012, f.frost);
        s.metal = metalSat - metalSat * f.frost;
        s.ao = mat(AOMultiplier) * f.ao;
        s.viewNormal = mul(f.nf, f.tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (f.proximity * f.flashBoosted + glow) +
                             ((mat(EmissiveTextureMultiplier) * (f.mask + f.emMap)) * mat(EmissiveMultiplier)) *
                                 (1.0 - clamp(f.blood, 0.0, 1.0) * 0.920000017)) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color1().x >= d4DitherThreshold(i.position().xy);
        s.alpha = O.alpha(d4Sample(albedo, uv.albedo).w, uv, i);
        return s;
    }
};
