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
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;
        float vertexGlow = i.texcoord18().x;

        float3 n = d4UnpackNormal(d4Sample(normal, uv.normal).xy);
        float3 nv = mul(n, i.tangentFrame());
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float flash = d4HitFlashFresnel(nv, g, vd);

        // Emission: the mask by the emissive map; the colour from two maps added.
        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float emLerp = saturate((mask * d4Sample(tex202, uv.emissive).x) * mat(EmissiveColorLerp) + vertexGlow);
        float3 emColor = mat(EmissiveColorSource) == 1.0
                             ? d4Sample(tex11, uv.emissiveColor).xyz + d4Sample(tex13, i.texcoord17().xy).xyz
                             : mat(EmissiveColor).xyz;

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float metalMap = d4Sample(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood;

        // Frost: an ice tint where the frozen state and the vertex mask allow, off the
        // subsurface.
        float frost = (d4FrostCoverFlat(vertexMask, obj, uv0.xy) *
                       (1.0 - d4Sample(tex145, uv.subsurface).x)) *
                      d4ActorSurfaceState().y;

        float3 color = lerp(d4Sample(albedo, uv.albedo).xyz, emColor, emLerp);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float wet = d4ActorWetness();
        color = hit.over(color) * d4WetDarkenMonster(metalness, wet);
        color = d4Frosted(color, frost);
        float3 highlight = d4ActorHighlight(dot(v, normalize(g)));
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());

        // The glow: the third map cubed, five times, at least 1, by the mask.
        float glow = mat(EmissiveTextureMultiplier) *
                     (max(d4Pow(d4Sample(tex203, i.texcoord16().xy).x, 3.0) * 5.0, 1.0) * mask + vertexGlow);
        glow = lerp(glow, mat(EmissiveMultiplier2) * glow, d4Sample(worldDyeMask, i.texcoord17().zw).x);

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = d4BloodiedRoughness(d4Sample(roughness, uv0.xy).x, blood) * d4WetRoughnessMonster(metalness, wet);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = d4Sample(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         d4BloodEmissionScale(blood) * glow + hit.emission()) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = d4Sample(albedo, uv.albedo).w;
        return s;
    }
};
