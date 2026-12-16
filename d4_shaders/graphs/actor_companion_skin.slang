// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The companions' skin (`companion_opaque_skin` and its alpha test): the companion's
// emission and frost, the frost kept off the subsurface mask, on the monster skin's UVs.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// CompanionOpaque without the fresnel lift or the sharpened mask; the override colour
/// is laid before the wetness and the rim glow lights the emission.
public struct CompanionSkin : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = MonsterLayoutSkin.uvs(i);
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;

        float2 baseRaw = sampleMap(normal, uv.normal).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);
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
        float3 frostNormal = frost.normalFromRaw(baseRaw, baseXy, baseZ, objectPos);

        float metalMap = sampleMap(metal, uv.metal).x;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = color * wet.darkening(metalMap);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(gDotV);
        float roughWet = sampleMap(roughness, uv0.xy).x * wet.smoothing(metalMap);

        actor::Surface s;
        s.albedo = actor::highlighted(color, highlight);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalMap);
        s.ao = mat(AOMultiplier) * aoMap;
        s.viewNormal = mul(frostNormal, tbn);
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (emMap + mask)) * mat(EmissiveMultiplier) + glow) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
