// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The companions' skin with the dye mask's three detail map sets
// (`companion_opaque_alphatest_skin`'s detail permutation).

#include "prelude.slangh"

/// Metal and AO in TEXCOORD12, albedo and the subsurface mask in 13, the normal in 14's xy
/// (detail set 1 in its zw, sets 2 and 3 in 15), the dye mask and the translucency in 16,
/// the emissive maps in 17.
public struct CompanionLayoutSkinDetail : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u;
        split(i.texcoord12(), u.maps.metal, u.maps.ao);
        split(i.texcoord13(), u.maps.albedo, u.subsurface);
        u.maps.normal = i.texcoord14().xy;
        u.translucency = i.texcoord16().zw;
        split(i.texcoord17(), u.maps.emissive, u.maps.emissiveColor);
        float4 objectPos = i.texcoord7();
        u.dissolveNoise = actor::boundsCylinderUv(objectPos);
        u.dissolveSwipe = u.dissolveNoise;
        return u;
    }
};

struct CompanionSkinDetailUvs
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

/// CompanionSkin with each detail set's normal laid over the base and its roughness
/// added; the frost bends the detailed normal.
public struct CompanionSkinDetail : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        CompanionSkinDetailUvs uvs = CompanionSkinDetailUvs(i);
        MonsterUvs uv = CompanionLayoutSkinDetail.uvs(i);
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = uvs.vertexMask;
        actor::DetailSets sets = actor::DetailSets(uvs.dyeMask, uvs.detail1, uvs.detail2, uvs.detail3);
        float3 n = sets.laid(unpackNormal(sampleMap(normal, uv.maps.normal).xy));

        float3 viewNormal = mul(n, px.tbn);
        actor::Rim rim = actor::Rim(px.glow(viewNormal));

        float mask = sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy).x;
        float emMap = actor::emissiveMap(uv.maps.emissive, px.gDotV);
        float3 emColor = actor::emissiveColor(px.objectPos, uv.maps.emissiveColor, D4_MATTEX_EMISSIVE);
        float4 albedoMap = sampleMap(albedo, uv.maps.albedo);
        float3 color = lerp(albedoMap.xyz, emColor, mat(EmissiveColorLerp) * mask + emMap);
        color = rim.over(color);

        // Frost, as the companion's, held off where the subsurface mask is set.
        float aoMap = sampleMap(ao, uv.maps.ao).x;
        actor::Frost frost =
            actor::Frost((actor::frostCover(vertexMask, aoMap, px.objectPos, px.uv0.xy) *
                          (1.0 - sampleMap(subsurfaceMaskMap, uv.subsurface).x)) * actor::surfaceState().y);
        float3 nFrosted = frost.normal(n, px.objectPos);

        float rough = sets.roughness(sampleMap(roughness, px.uv0.xy).x);

        float metalMap = sampleMap(metal, uv.maps.metal).x;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = color * wet.darkening(metalMap);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(px.gDotV);
        float roughWet = rough * wet.smoothing(metalMap);

        actor::Surface s;
        s.albedo = actor::highlighted(color, highlight);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalMap);
        s.ao = mat(AOMultiplier) * aoMap;
        s.viewNormal = mul(nFrosted, px.tbn);
        s.emission = actor::emitted(highlight, (mat(EmissiveTextureMultiplier) * (emMap + mask)) *
                                    mat(EmissiveMultiplier) + rim.glow);
        s.visible = fadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
