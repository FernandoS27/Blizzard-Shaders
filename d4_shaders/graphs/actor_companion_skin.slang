// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The companions' skin (`companion_opaque_skin` and its alpha test): the companion's
// emission and frost, the frost kept off the subsurface mask, on the monster skin's UVs.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// CompanionOpaque without the fresnel lift or the sharpened mask; the override colour
/// is laid before the wetness and the rim glow lights the emission.
public struct CompanionSkin : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = MonsterLayoutSkin.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;

        float2 t2 = d4Sample(normal, uv.normal).xy * 2.0;
        float2 nb = t2 - 1.0;
        float zb = d4NormalZ(nb);
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(float3(nb, zb), tbn);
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
        float3 nf = d4FrostNormalFromRaw(t2, nb, zb, frost, obj);

        float metalMap = d4Sample(metal, uv.metal).x;
        float wet = d4ActorWetness();
        color = color * d4WetDarkenMonster(metalMap, wet);
        color = d4Frosted(color, frost);
        float3 highlight = d4ActorHighlight(gDotV);
        float roughWet = d4Sample(roughness, uv0.xy).x * d4WetRoughnessMonster(metalMap, wet);

        D4ActorSurface s;
        s.albedo = d4Highlighted(color, highlight);
        s.roughness = d4FrostedRoughness(roughWet, frost);
        s.metal = d4FrostedMetal(metalMap, frost);
        s.ao = mat(AOMultiplier) * aoMap;
        s.viewNormal = mul(nf, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (emMap + mask)) * mat(EmissiveMultiplier) + glow) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
