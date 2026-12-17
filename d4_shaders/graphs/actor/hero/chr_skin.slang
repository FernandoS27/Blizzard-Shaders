// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `chr_opaque_skin_noCustomization` and `merc_opaque_skin`: the hero's subsurface
// (graphs/actor/hero/skin.slang) without the dye or the character fresnel: the
// detail sets' normals and roughness over the maps, blood, the override colour,
// the flash, wetness and frost sparing the subsurface.

#include "prelude.slangh"

/// Metal and AO in TEXCOORD12, albedo and the subsurface mask in 13, the normal in 14's
/// xy, the translucency in 16's zw, the emissive maps in 17.
public struct ChrLayoutSkin : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        split(i.texcoord12(), u.maps.metal, u.maps.ao);
        split(i.texcoord13(), u.maps.albedo, u.subsurface);
        u.maps.normal = i.texcoord14().xy;
        u.translucency = i.texcoord16().zw;
        split(i.texcoord17(), u.maps.emissive, u.maps.emissiveColor);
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

struct ChrSkinUvs
{
    float vertexMask;
    float2 detail1, detail2, detail3, dyeMask;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        detail1 = i.texcoord14().zw;
        split(i.texcoord15(), detail2, detail3);
        dyeMask = i.texcoord16().xy;
    }
};

public struct ChrSkin<O : IChrSkinOrder> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        ChrSkinUvs uvs = ChrSkinUvs(i);
        MonsterUvs uv = ChrLayoutSkin.uvs(i);
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = uvs.vertexMask;

        actor::DetailSets sets = actor::DetailSets(uvs.dyeMask, uvs.detail1, uvs.detail2, uvs.detail3);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laid(unpackNormal(sampleMap(normal, uv.maps.normal).xy));

        float3 viewNormal = mul(n, px.tbn);

        float ao = sampleMap(ao, uv.maps.ao).x;

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow,
        // off the subsurface.
        float subsurface = sampleMap(subsurfaceMaskMap, uv.subsurface).x;
        actor::Frost frost =
            actor::Frost((actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy) * (1.0 - subsurface)) *
                         actor::surfaceState().y);
        float3 nFrosted = frost.normal(n, px.objectPos);

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy).x;
        actor::Emissive em = actor::Emissive(mask, px, uv.maps);

        float roughDetail = sets.roughness(sampleMap(roughness, px.uv0.xy).x);

        // Albedo: toward the emissive colour, then blood, the override colour, the flash,
        // wetness and frost.
        float4 albedoMap = sampleMap(albedo, uv.maps.albedo);
        float3 color = em.over(albedoMap.xyz);
        actor::Blood blood = px.blood();
        float glow = px.glow(viewNormal);
        color = O.color(color, blood, actor::overrideColor(), glow);

        actor::HitFlash hit = px.hit(viewNormal);
        color = hit.over(color);

        float metalMap = sampleMap(metal, uv.maps.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = color * wet.darkening(metalness);
        float3 highlight = actor::highlight(px.gDotV);
        color = frost.albedo(color);
        float roughWet = blood.roughness(roughDetail) * wet.smoothing(metalness);

        actor::Surface s;
        s.albedo = actor::highlighted(color, highlight);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrosted, px.tbn);
        s.emission = actor::emitted(highlight,
                                    O.emission(em.term(), 1.0 - clamp(blood.cover, 0.0, 1.0) *
                                               actor::kBloodEmissionHidden, glow, hit.emission()));
        s.visible = fadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
