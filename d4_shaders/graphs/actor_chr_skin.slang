// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `chr_opaque_skin_noCustomization` and `merc_opaque_skin`: the hero's subsurface
// (graphs/actor_hero_skin.slang) without the dye or the character fresnel: the
// detail sets' normals and roughness over the maps, blood, the override colour,
// the flash, wetness and frost sparing the subsurface.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and AO in TEXCOORD12, albedo and the subsurface mask in 13, the normal in 14's
/// xy, the translucency in 16's zw, the emissive maps in 17.
public struct ChrLayoutSkin : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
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
    static float3 color(float3 color, actor::Blood blood, float4 over, float glow);
    static float emission(float emissive, float lit, float glow, float flash);
}

/// `chr_opaque_skin_noCustomization`: blood, then the override colour; the glow beside the flash.
public struct ChrSkinOrderChr : IChrSkinOrder
{
    public static float3 color(float3 color, actor::Blood blood, float4 over, float glow)
    {
        return lerp(blood.albedo(color), over.xyz, over.w * glow);
    }
    public static float emission(float emissive, float lit, float glow, float flash) { return (flash + glow) + emissive * lit; }
};

/// `merc_opaque_skin`: the override colour, then blood; the glow bloodied with the map.
public struct ChrSkinOrderMerc : IChrSkinOrder
{
    public static float3 color(float3 color, actor::Blood blood, float4 over, float glow)
    {
        return blood.albedo(lerp(color, over.xyz, over.w * glow));
    }
    public static float emission(float emissive, float lit, float glow, float flash) { return lit * (emissive + glow) + flash; }
};

public struct ChrSkin<O : IChrSkinOrder> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = ChrLayoutSkin.uvs(i);
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvC = float4(i.texcoord14().zw, i.texcoord15().xy), uvD = float4(i.texcoord15().zw, i.texcoord16().xy);
        float vertexMask = i.texcoord11().z;

        actor::DetailSets sets = actor::DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laid(unpackNormal(sampleMap(normal, uv.normal).xy));

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float ao = sampleMap(ao, uv.ao).x;
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow,
        // off the subsurface.
        float subsurface = sampleMap(tex145, uv.subsurface).x;
        actor::Frost frost = actor::Frost((actor::frostCover(vertexMask, ao, objectPos, uv0.xy) * (1.0 - subsurface)) * actor::surfaceState().y);
        float3 nFrosted = frost.normal(n, objectPos);

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x;
        float emMap = actor::emissiveMap(uv.emissive, gDotV);
        float emLerp = mask * mat(EmissiveColorLerp) + emMap;
        float3 emColor = actor::emissiveColor(objectPos, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        float roughDetail = sets.roughness(sampleMap(roughness, uv0.xy).x);

        // Albedo: toward the emissive colour, then blood, the override colour, the flash,
        // wetness and frost.
        float4 albedoMap = sampleMap(albedo, uv.albedo);
        float3 color = lerp(albedoMap.xyz, emColor, emLerp);
        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        float glow = actor::rimGlow(normalize(viewNormal), actor::boundsHeight(objectPos));
        color = O.color(color, blood, actor::overrideColor(), glow);

        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        color = hit.over(color);

        float metalMap = sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = color * wet.darkening(metalness);
        float3 highlight = actor::highlight(gDotV);
        color = frost.albedo(color);
        float roughWet = blood.roughness(roughDetail) * wet.smoothing(metalness);

        actor::Surface s;
        s.albedo = actor::highlighted(color, highlight);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrosted, tbn);
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         O.emission((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier),
                                    1.0 - clamp(blood.cover, 0.0, 1.0) * actor::kBloodEmissionHidden, glow, hit.emission())) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
