// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The companions' skin (`companion_opaque_skin` and its alpha test): the companion's
// emission and frost, the frost kept off the subsurface mask, on the monster skin's UVs.

#include "prelude.slangh"

struct CompanionSkinUvs
{
    float vertexMask;
    [ForceInline] __init(Interpolants i) { vertexMask = i.texcoord11().z; }
};

/// CompanionOpaque without the fresnel lift or the sharpened mask; the override colour
/// is laid before the wetness and the rim glow lights the emission.
public struct CompanionSkin : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        CompanionSkinUvs uvs = CompanionSkinUvs(i);
        MonsterUvs uv = MonsterLayoutSkin.uvs(i);
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = uvs.vertexMask;

        float2 baseRaw = sampleMap(normal, uv.maps.normal).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 viewNormal = mul(float3(baseXy, baseZ), px.tbn);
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
        float3 frostNormal = frost.normalFromRaw(baseRaw, baseXy, baseZ, px.objectPos);

        float metalMap = sampleMap(metal, uv.maps.metal).x;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = color * wet.darkening(metalMap);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(px.gDotV);
        float roughWet = sampleMap(roughness, px.uv0.xy).x * wet.smoothing(metalMap);

        actor::Surface s;
        s.albedo = actor::highlighted(color, highlight);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalMap);
        s.ao = mat(AOMultiplier) * aoMap;
        s.viewNormal = mul(frostNormal, px.tbn);
        s.emission = actor::emitted(highlight, (mat(EmissiveTextureMultiplier) * (emMap + mask)) *
                                    mat(EmissiveMultiplier) + rim.glow);
        s.visible = fadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
