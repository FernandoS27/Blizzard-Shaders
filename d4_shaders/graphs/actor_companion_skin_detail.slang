// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The companions' skin with the dye mask's three detail map sets
// (`companion_opaque_alphatest_skin`'s detail permutation).

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and AO in TEXCOORD12, albedo and the subsurface mask in 13, the normal in 14's xy
/// (detail set 1 in its zw, sets 2 and 3 in 15), the dye mask and the translucency in 16,
/// the emissive maps in 17.
public struct CompanionLayoutSkinDetail : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u;
        u.metal = i.texcoord12().xy;
        u.ao = i.texcoord12().zw;
        u.albedo = i.texcoord13().xy;
        u.subsurface = i.texcoord13().zw;
        u.normal = i.texcoord14().xy;
        u.translucency = i.texcoord16().zw;
        u.emissive = i.texcoord17().xy;
        u.emissiveColor = i.texcoord17().zw;
        float4 objectPos = i.texcoord7();
        u.dissolveNoise = actor::boundsCylinderUv(objectPos);
        u.dissolveSwipe = u.dissolveNoise;
        return u;
    }
};

/// CompanionSkin with each detail set's normal laid over the base and its roughness
/// added; the frost bends the detailed normal.
public struct CompanionSkinDetail : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = CompanionLayoutSkinDetail.uvs(i);
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;
        actor::DetailSets sets = actor::DetailSets(i.texcoord16().xy, i.texcoord14().zw, i.texcoord15().xy, i.texcoord15().zw);
        float3 n = sets.laid(unpackNormal(sampleMap(normal, uv.normal).xy));

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);
        float glow = actor::rimGlow(normalize(viewNormal), actor::boundsHeight(objectPos));

        float3 viewVec = normalize(normalize(-viewPos));
        float gDotV = dot(viewVec, normalize(geomNormal));
        float mask = sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x;
        float emMap = actor::emissiveMap(uv.emissive, gDotV);
        float3 emColor = actor::emissiveColor(objectPos, uv.emissiveColor, D4_MATTEX_EMISSIVE);
        float4 albedoMap = sampleMap(albedo, uv.albedo);
        float3 color = lerp(albedoMap.xyz, emColor, mat(EmissiveColorLerp) * mask + emMap);
        float4 over = actor::overrideColor();
        color = lerp(color, over.xyz, over.w * glow);

        // Frost, as the companion's, held off where the subsurface mask is set.
        float aoMap = sampleMap(ao, uv.ao).x;
        actor::Frost frost = actor::Frost((actor::frostCover(vertexMask, aoMap, objectPos, uv0.xy) *
                       (1.0 - sampleMap(tex145, uv.subsurface).x)) *
                      actor::surfaceState().y);
        float3 nFrosted = frost.normal(n, objectPos);

        float rough = sets.roughness(sampleMap(roughness, uv0.xy).x);

        float metalMap = sampleMap(metal, uv.metal).x;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = color * wet.darkening(metalMap);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(gDotV);
        float roughWet = rough * wet.smoothing(metalMap);

        actor::Surface s;
        s.albedo = actor::highlighted(color, highlight);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalMap);
        s.ao = mat(AOMultiplier) * aoMap;
        s.viewNormal = mul(nFrosted, tbn);
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (emMap + mask)) * mat(EmissiveMultiplier) + glow) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
