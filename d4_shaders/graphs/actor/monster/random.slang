// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `monster_opaque_skin_randomVariation`: the monster skin with a second look (normal,
// colour, emissive mask, metal, roughness and AO) blended in by a variation mask, the
// colour shifted along a gradient by the actor's random value and darkened toward
// its edges, which the alpha test cuts.

#include "prelude.slangh"

/// Metal and the variant normal in TEXCOORD12, the variant roughness and albedo in 13,
/// an edge map and the subsurface mask in 14, AO and the second edge map in 15, the
/// normal and the translucency in 16, the variant AO and the emissive map in 17, the
/// emissive colour and the variation mask in 18.
public struct MonsterLayoutRandom : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u;
        u.maps.metal = i.texcoord12().xy;
        u.subsurface = i.texcoord14().zw;
        u.maps.albedo = i.texcoord13().zw;
        u.maps.ao = i.texcoord15().xy;
        split(i.texcoord16(), u.maps.normal, u.translucency);
        u.maps.emissive = i.texcoord17().zw;
        u.maps.emissiveColor = i.texcoord18().xy;
        u.dissolveNoise = float2(0.0, 0.0);
        u.dissolveSwipe = float2(0.0, 0.0);
        return u;
    }
};

struct MonsterSkinRandomUvs
{
    float vertexMask;
    float2 variantNormal, variantRoughness, edgeNoise, edgeNoise2, variantAo, variation;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        variantNormal = i.texcoord12().zw;
        variantRoughness = i.texcoord13().xy;
        edgeNoise = i.texcoord14().xy;
        edgeNoise2 = i.texcoord15().zw;
        variantAo = i.texcoord17().xy;
        variation = i.texcoord18().zw;
    }
};

public struct MonsterSkinRandom : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterSkinRandomUvs uvs = MonsterSkinRandomUvs(i);
        MonsterUvs uv = MonsterLayoutRandom.uvs(i);
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = uvs.vertexMask;
        float variation = sampleMapWith(actor::variationMap, variationSampler, uvs.variation).x;

        float3 nVariant = unpackNormal(sampleMap(actor::variantNormalMap, uvs.variantNormal).xy);
        float3 n = lerp(unpackNormal(sampleMap(normal, uv.maps.normal).xy), nVariant, variation);
        float edgeMap = sampleMap(actor::edgeNoiseMap, uvs.edgeNoise).x * sampleMap(actor::edgeNoise2Map, uvs.edgeNoise2).x;
        float edge = saturate(powExp2(edgeMap, mat(EdgeColorPower)));
        float3 viewNormal = mul(n, px.tbn);

        // The colour: the variant's toward its edges, shifted along the gradient row the
        // actor's random value picks, the edge colour away from them.
        float4 albedoMap = sampleMap(albedo, uv.maps.albedo);
        float3 base = lerp(albedoMap.xyz, sampleMap(actor::variantAlbedoMap, px.uv0.xy).xyz, saturate((variation + 1.0) - edge));
        float shiftU = saturate(mat(ColorGradientUAdd) + dot(base, kRec709Luma));
        float3 shifted = lerp(base, sampleMap(actor::colorRampMap, float2(shiftU, actor::frostScroll())).xyz * base, mat(ColorGradientIntensity));
        float3 edged = lerp(mat(EdgeColor).xyz * shifted, shifted, edge);

        float emMask = sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy).x;
        float mask = lerp(emMask, sampleMap(actor::variantEmissiveMap, px.uv0.xy).x, variation);
        actor::Emissive em = actor::Emissive(mask, px, uv.maps);

        actor::Blood blood = px.blood();
        actor::HitFlash hit = px.hit(viewNormal);
        float metalMap = lerp(sampleMap(metal, uv.maps.metal).x, mat(Metalness), variation);
        float metalness = metalMap - metalMap * blood.cover;
        float height = actor::boundsHeight(px.objectPos);
        actor::Rim rim = actor::Rim(actor::rimGlow(normalize(viewNormal), height));

        actor::Frost frost = actor::Frost(actor::frostCoverFlat(vertexMask, px.objectPos, px.uv0.xy) *
                                          (1.0 - sampleMap(subsurfaceMaskMap, uv.subsurface).x) *
                                          actor::surfaceState().y);

        float3 color = em.over(edged);
        color = blood.albedo(color);
        color = rim.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color) * wet.darkening(metalness);
        float highlightFresnel = actor::highlightFresnel(px.gDotV);
        color = frost.albedo(color);
        float3 highlight = actor::highlightColor() * highlightFresnel;

        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());
        float roughMap = lerp(sampleMap(roughness, px.uv0.xy).x, sampleMap(actor::variantRoughnessMap, uvs.variantRoughness).x, variation);
        float aoMap = lerp(sampleMap(ao, uv.maps.ao).x, sampleMap(actor::variantAoMap, uvs.variantAo).x, variation);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = blood.roughness(roughMap) * wet.smoothing(metalness);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * aoMap;
        s.viewNormal = viewNormal;
        s.emission = actor::emitted(highlight, (hit.emission() + rim.glow) + em.term() * blood.emissionScale());
        s.visible = fadeKept(i);
        s.alpha = albedoMap.w * edgeMap;
        return s;
    }
};
