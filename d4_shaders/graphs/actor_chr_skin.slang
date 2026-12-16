// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `chr_opaque_skin_noCustomization` and `merc_opaque_skin`: the hero's subsurface
// (graphs/actor_hero_skin.slang) without the dye or the character fresnel: the
// detail sets' normals and roughness over the maps, blood, the override colour,
// the flash, wetness and frost sparing the subsurface.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and AO in TEXCOORD12, albedo and the subsurface mask in 13, the normal in 14's
/// xy, the translucency in 16's zw, the emissive maps in 17.
public struct ChrLayoutSkin : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.metal = i.texcoord12().xy;
        u.ao = i.texcoord12().zw;
        u.albedo = i.texcoord13().xy;
        u.subsurface = i.texcoord13().zw;
        u.normal = i.texcoord14().xy;
        u.translucency = i.texcoord16().zw;
        u.emissive = i.texcoord17().xy;
        u.emissiveColor = i.texcoord17().zw;
        return u;
    }
};

/// Where blood and the override colour fall: in the albedo, which goes on first; in the
/// emission, where the glow joins.
public interface IChrSkinOrder
{
    static float3 color(float3 color, float blood, float4 over, float glow);
    static float emission(float emissive, float lit, float glow, float flash);
}

/// `chr_opaque_skin_noCustomization`: blood, then the override colour; the glow beside the flash.
public struct ChrSkinOrderChr : IChrSkinOrder
{
    public static float3 color(float3 color, float blood, float4 over, float glow)
    {
        return lerp(lerp(color, mat(BloodColor).xyz, blood), over.xyz, over.w * glow);
    }
    public static float emission(float emissive, float lit, float glow, float flash) { return (flash + glow) + emissive * lit; }
};

/// `merc_opaque_skin`: the override colour, then blood; the glow bloodied with the map.
public struct ChrSkinOrderMerc : IChrSkinOrder
{
    public static float3 color(float3 color, float blood, float4 over, float glow)
    {
        return lerp(lerp(color, over.xyz, over.w * glow), mat(BloodColor).xyz, blood);
    }
    public static float emission(float emissive, float lit, float glow, float flash) { return lit * (emissive + glow) + flash; }
};

public struct ChrSkin<O : IChrSkinOrder> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = ChrLayoutSkin.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvC = float4(i.texcoord14().zw, i.texcoord15().xy), uvD = float4(i.texcoord15().zw, i.texcoord16().xy);
        float vertexMask = i.texcoord11().z;

        D4DetailSets sets = D4DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laid(d4UnpackNormal(d4Sample(normal, uv.normal).xy));

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uv.ao).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow,
        // off the subsurface.
        float subsurface = d4Sample(tex145, uv.subsurface).x;
        float frost = (d4FrostCover(vertexMask, ao, obj, uv0.xy) * (1.0 - subsurface)) * d4ActorSurfaceState().y;
        float3 nFrosted = d4FrostNormal(n, frost, obj);

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float emMap = d4ActorEmissiveMap(uv.emissive, gDotV);
        float emLerp = mask * mat(EmissiveColorLerp) + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        float roughDetail = sets.roughness(d4Sample(roughness, uv0.xy).x);

        // Albedo: toward the emissive colour, then blood, the override colour, the flash,
        // wetness and frost.
        float4 albedoMap = d4Sample(albedo, uv.albedo);
        float3 color = lerp(albedoMap.xyz, emColor, emLerp);
        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));
        color = O.color(color, blood, d4ActorOverrideColor(), glow);

        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        color = hit.over(color);

        float metalMap = d4Sample(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood;
        float wet = d4ActorWetness();
        color = color * d4WetDarkenMonster(metalness, wet);
        float3 highlight = d4ActorHighlight(gDotV);
        color = d4Frosted(color, frost);
        float roughWet = d4BloodiedRoughness(roughDetail, blood) * d4WetRoughnessMonster(metalness, wet);

        D4ActorSurface s;
        s.albedo = d4Highlighted(color, highlight);
        s.roughness = d4FrostedRoughness(roughWet, frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrosted, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         O.emission((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier),
                                    1.0 - clamp(blood, 0.0, 1.0) * 0.920000017, glow, hit.emission())) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
