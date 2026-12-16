// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The companions' skin with the dye mask's three detail map sets
// (`companion_opaque_alphatest_skin`'s detail permutation).

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and AO in TEXCOORD12, albedo and the subsurface mask in 13, the normal in 14's xy
/// (detail set 1 in its zw, sets 2 and 3 in 15), the dye mask and the translucency in 16,
/// the emissive maps in 17.
public struct CompanionLayoutSkinDetail : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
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
        float4 obj = i.texcoord7();
        u.dissolveNoise = float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2));
        u.dissolveSwipe = u.dissolveNoise;
        return u;
    }
};

/// CompanionSkin with each detail set's normal laid over the base and its roughness
/// added; the frost bends the detailed normal.
public struct CompanionSkinDetail : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = CompanionLayoutSkinDetail.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;
        D4DetailSets sets = D4DetailSets(i.texcoord16().xy, i.texcoord14().zw, i.texcoord15().xy, i.texcoord15().zw);
        float3 n = sets.laid(d4UnpackNormal(d4Sample(normal, uv.normal).xy));

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));

        float3 v = normalize(normalize(-p));
        float gDotV = dot(v, normalize(g));
        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float emMap = d4ActorEmissiveMap(uv.emissive, gDotV);
        float3 emColor = d4ActorEmissiveColor(obj, uv.emissiveColor, D4_MATTEX_EMISSIVE);
        float4 albedoMap = d4Sample(albedo, uv.albedo);
        float3 color = lerp(albedoMap.xyz, emColor, mat(EmissiveColorLerp) * mask + emMap);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glow);

        // Frost, as the companion's, held off where the subsurface mask is set.
        float aoMap = d4Sample(ao, uv.ao).x;
        float frost = (d4FrostCover(vertexMask, aoMap, obj, uv0.xy) *
                       (1.0 - d4Sample(tex145, uv.subsurface).x)) *
                      d4ActorSurfaceState().y;
        float3 nFrosted = d4FrostNormal(n, frost, obj);

        float rough = sets.roughness(d4Sample(roughness, uv0.xy).x);

        float metalMap = d4Sample(metal, uv.metal).x;
        float wet = d4ActorWetness();
        color = color * d4WetDarkenMonster(metalMap, wet);
        color = d4Frosted(color, frost);
        float3 highlight = d4ActorHighlight(gDotV);
        float roughWet = rough * d4WetRoughnessMonster(metalMap, wet);

        D4ActorSurface s;
        s.albedo = d4Highlighted(color, highlight);
        s.roughness = d4FrostedRoughness(roughWet, frost);
        s.metal = d4FrostedMetal(metalMap, frost);
        s.ao = mat(AOMultiplier) * aoMap;
        s.viewNormal = mul(nFrosted, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (emMap + mask)) * mat(EmissiveMultiplier) + glow) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
