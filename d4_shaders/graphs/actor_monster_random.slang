// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `monster_opaque_skin_randomVariation`: the monster skin with a second look (normal,
// colour, emissive mask, metal, roughness and AO) blended in by a variation mask, the
// colour shifted along a gradient by the actor's random value and darkened toward
// its edges, which the alpha test cuts.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

// The variation mask's sampler (its register per slot).
#ifndef D4_S_variationSampler
#define D4_S_variationSampler s0
#endif
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_variationSampler, 2)]]
#endif
SamplerState variationSampler : register(D4_S_variationSampler);

/// Metal and the variant normal in TEXCOORD12, the variant roughness and albedo in 13,
/// an edge map and the subsurface mask in 14, AO and the second edge map in 15, the
/// normal and the translucency in 16, the variant AO and the emissive map in 17, the
/// emissive colour and the variation mask in 18.
public struct MonsterLayoutRandom : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u;
        u.metal = i.texcoord12().xy;
        u.subsurface = i.texcoord14().zw;
        u.albedo = i.texcoord13().zw;
        u.ao = i.texcoord15().xy;
        u.normal = i.texcoord16().xy;
        u.translucency = i.texcoord16().zw;
        u.emissive = i.texcoord17().zw;
        u.emissiveColor = i.texcoord18().xy;
        u.dissolveNoise = float2(0.0, 0.0);
        u.dissolveSwipe = float2(0.0, 0.0);
        return u;
    }
};

public struct MonsterSkinRandom : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = MonsterLayoutRandom.uvs(i);
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;
        float variation = sampleMapWith(tex108, variationSampler, i.texcoord18().zw).x;

        float3 nVariant = unpackNormal(sampleMap(tex48, i.texcoord12().zw).xy);
        float3 n = lerp(unpackNormal(sampleMap(normal, uv.normal).xy), nVariant, variation);
        float edgeMap = sampleMap(tex97, i.texcoord14().xy).x * sampleMap(tex98, i.texcoord15().zw).x;
        float edge = saturate(powExp2(edgeMap, mat(EdgeColorPower)));
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // The colour: the variant's toward its edges, shifted along the gradient row the
        // actor's random value picks, the edge colour away from them.
        float4 albedoMap = sampleMap(albedo, uv.albedo);
        float3 base = lerp(albedoMap.xyz, sampleMap(tex11, uv0.xy).xyz, saturate((variation + 1.0) - edge));
        float shiftU = saturate(mat(ColorGradientUAdd) + dot(base, kRec709Luma));
        float3 shifted = lerp(base, sampleMap(tex89, float2(shiftU, actor::frostScroll())).xyz * base, mat(ColorGradientIntensity));
        float3 edged = lerp(mat(EdgeColor).xyz * shifted, shifted, edge);

        float emMask = sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x;
        float mask = lerp(emMask, sampleMap(tex201, uv0.xy).x, variation);
        float emMap = actor::emissiveMap(uv.emissive, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(objectPos, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float metalMap = lerp(sampleMap(metal, uv.metal).x, mat(Metalness), variation);
        float metalness = metalMap - metalMap * blood.cover;
        float height = actor::boundsHeight(objectPos);
        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();

        actor::Frost frost = actor::Frost(actor::frostCoverFlat(vertexMask, objectPos, uv0.xy) *
                      (1.0 - sampleMap(tex145, uv.subsurface).x) * actor::surfaceState().y);

        float3 color = lerp(edged, emColor, emLerp);
        color = blood.albedo(color);
        color = lerp(color, over.xyz, over.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color) * wet.darkening(metalness);
        float highlightFresnel = actor::highlightFresnel(gDotV);
        color = frost.albedo(color);
        float3 highlight = actor::highlightColor() * highlightFresnel;

        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());
        float roughMap = lerp(sampleMap(roughness, uv0.xy).x, sampleMap(tex112, i.texcoord13().xy).x, variation);
        float aoMap = lerp(sampleMap(ao, uv.ao).x, sampleMap(tex120, i.texcoord17().xy).x, variation);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = blood.roughness(roughMap) * wet.smoothing(metalness);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * aoMap;
        s.viewNormal = viewNormal;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (hit.emission() + glow) +
                             ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                                 blood.emissionScale()) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = albedoMap.w * edgeMap;
        return s;
    }
};
