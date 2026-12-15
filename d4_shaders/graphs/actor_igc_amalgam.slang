// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `IGC_SLA_amalgam_monster_opaque_subsurface_pbr`: the monster skin without the rim glow
// and the override colour; its emissive colour is two maps added, its emission a
// third map's cubed glow, lifted by a vertex value and lerped by the world dye mask.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// Metal and albedo in TEXCOORD12, the subsurface mask and AO in 13, the normal and the
/// translucency in 14; the emissive mask in 15.zw, the glow and the first colour map in
/// 16, the second colour map and the world dye mask in 17.
public struct IgcAmalgamLayout : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.metal = i.texcoord12().xy;
        u.albedo = i.texcoord12().zw;
        u.subsurface = i.texcoord13().xy;
        u.ao = i.texcoord13().zw;
        u.normal = i.texcoord14().xy;
        u.translucency = i.texcoord14().zw;
        u.emissive = i.texcoord15().zw;
        u.emissiveColor = i.texcoord16().zw;
        return u;
    }
};

public struct IgcAmalgamSkin : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = IgcAmalgamLayout.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;
        float vertexGlow = i.texcoord18().x;

        float2 nb = d4Sample(normal, uv.normal).xy * 2.0 - 1.0;
        float3 n = float3(nb, sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0)));
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3 nv = mul(n, float3x3(t.xyz, bitangent, g));
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float flash = igcFlashFresnel(nv, g, vd);

        // Emission: the mask by the emissive map; the colour from two maps added.
        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float emLerp = saturate((mask * d4Sample(tex202, uv.emissive).x) * mat(EmissiveColorLerp) + vertexGlow);
        float3 emColor = mat(EmissiveColorSource) == 1.0
                             ? d4Sample(tex11, uv.emissiveColor).xyz + d4Sample(tex13, i.texcoord17().xy).xyz
                             : mat(EmissiveColor).xyz;

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
        float metalMap = d4Sample(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood;

        // Frost: an ice tint where the frozen state and the vertex mask allow, off the
        // subsurface.
        float frostLow = saturate((vertexMask - 0.100000001) * 2.0);
        float frostFine = frostLow * d4Sample(tex46, obj.xy * 1.25).x;
        float frostCoarse = d4Sample(tex46, obj.xy * 2.5).x *
                            saturate(exp2(log2(saturate((saturate(vertexMask) - 0.349999994) * 2.0)) * 5.0));
        float frostBase = d4Sample(tex46, mad(uv0.xy, 2.0, d4FrostScroll())).x;
        float frost = (saturate(frostBase * (frostCoarse + frostLow * 0.699999988 * (frostFine * frostFine)) *
                                saturate(exp2(log2(d4BoundsAt(obj, 2) * 1.25) * 10.0))) *
                       (1.0 - d4Sample(tex145, uv.subsurface).x)) *
                      d4ActorSurfaceState().y;

        float3 color = lerp(d4Sample(albedo, uv.albedo).xyz, emColor, emLerp);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        float wetDarken = (saturate(0.600000024 - metalness * 0.180000007) * -0.649999976) * wet + 1.0;
        color = (proximity * ((tinted - color) + (flashColor - tinted) * saturate(flashBoosted)) + color) * wetDarken;
        color = lerp(color, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - dot(v, normalize(g))) * mat(ChrHighlightFresnelPower));
        float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
        float death = saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - floor(saturate(d4DeathDarkenHeld() * 10000.0)));
        float metalSat = saturate(metalness * 1.20000005);

        // The glow: the third map cubed, five times, at least 1, by the mask.
        float glow = mat(EmissiveTextureMultiplier) *
                     (max(exp2(log2(d4Sample(tex203, i.texcoord16().xy).x) * 3.0) * 5.0, 1.0) * mask + vertexGlow);
        glow = lerp(glow, mat(EmissiveMultiplier2) * glow, d4Sample(worldDyeMask, i.texcoord17().zw).x);

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = lerp(d4Sample(roughness, uv0.xy).x, 0.100000001, blood) *
                      (wet * (metalness * 0.108000003 - 0.360000014) + 1.0);
        s.metal = metalSat - metalSat * frost;
        s.ao = d4Sample(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017) * glow + proximity * flashBoosted) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = d4Sample(albedo, uv.albedo).w;
        return s;
    }
};
