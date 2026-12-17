// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' twitching cloth (`hero_opaque_cloth_twitch` and its alpha test): the cloth
// with its normal, roughness, albedo and emissive mask also read at a second UV set and
// mixed in by a vertex weight.

#include "prelude.slangh"
__include "graphs/actor/hero/cloth";

struct HeroClothTwitchUvs
{
    float vertexMask;
    float2 metal, ao, albedo, normal, detail1, detail2, detail3, dyeMask, flow, emissive, emissiveColor;
    float4 twitch;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord10().z;
        split(i.texcoord11(), metal, ao);
        split(i.texcoord12(), albedo, normal);
        split(i.texcoord13(), detail1, detail2);
        split(i.texcoord14(), detail3, dyeMask);
        split(i.texcoord15(), flow, emissive);
        emissiveColor = i.texcoord16().xy;
        twitch = i.texcoord17();
    }
};

/// TEXCOORD17: x the twitch's weight, yz its UV. Metal and AO in TEXCOORD11, albedo and
/// the normal in 12, the detail sets in 13 and 14, the flow map and emissive map in 15.
public struct HeroClothTwitch<D : IHeroDissolve> : actor::IAnisoGraph
{
    public static float3 flow(Interpolants i)
    {
        HeroClothTwitchUvs uv = HeroClothTwitchUvs(i);
        float2 flowXy = toSigned(sampleMap(flowMap, uv.flow).xy);
        return float3(flowXy, mat(AnisoFlowMapStrength));
    }

    public static actor::Surface evaluate(Interpolants i)
    {
        HeroClothTwitchUvs uv = HeroClothTwitchUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 twitch = uv.twitch;
        float twitchWeight = twitch.x, baseWeight = 1.0 - twitch.x;
        float2 uvTwitch = twitch.yz;
        float vertexMask = uv.vertexMask;

        actor::DetailSets sets = actor::DetailSets(uv.dyeMask, uv.detail1, uv.detail2, uv.detail3);

        // Normal: the base map and the twitch's mixed, then each detail set's map laid over.
        float3 mixedN = unpackNormal(sampleMap(normal, uvTwitch).xy) * twitchWeight +
                        unpackNormal(sampleMap(normal, uv.normal).xy) * baseWeight;
        float3 n = sets.laidStepwise(mixedN);

        float3 viewNormal = mul(n, px.tbn);

        float ao = sampleMap(ao, uv.ao).x;
        float nDotV = dot(px.viewVec, normalize(viewNormal));

        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));

        float4 albedoBase = sampleMap(albedo, uv.albedo);
        float3 albedoMap = albedoBase.xyz * baseWeight + sampleMap(albedo, uvTwitch).xyz * twitchWeight;
        actor::Dye dye = actor::Dye(px.uv0.xy, sets.mask, albedoMap, sampleMap(roughness, px.uv0.xy).x * baseWeight +
                                    sampleMap(roughness, uvTwitch).x * twitchWeight);

        float emMask = sampleMap(emissiveMaskMap, px.uv0.xy).x * baseWeight + sampleMap(emissiveMaskMap, uvTwitch).x *
                       twitchWeight;
        float twoSided = mat(FresnelDoubleSided);
        float mask = actor::emissiveSharpen(emMask);
        actor::Emissive em = actor::Emissive(mask, px, uv.emissive, uv.emissiveColor);

        float roughDetail = sets.roughness(dye.roughness);
        float3 nFrosted = frost.normal(n, px.objectPos);
        float3 base = dye.over(albedoMap);
        float3 nvFrosted = mul(nFrosted, px.tbn);
        float chrFresnel =
            ((sampleMap(worldDyeMask, px.uv0.xy).x *
              actor::fresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) * mat(FresnelStrength)) *
                           roughDetail;
        float3 color = em.over(base);
        float3 nvFrostedUnit = normalize(nvFrosted);
        actor::Blood blood = px.blood();
        actor::HitFlash hit = px.hit(viewNormal);
        float metalMap = matOn(UsesDyeOpacityPackedTexture) ? dye.tex.z : sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        float height = actor::boundsHeight(px.objectPos);
        color = blood.albedo(color);
        float glowBefore = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();
        color = lerp(color, over.xyz, over.w * glowBefore);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float highlightFresnel = actor::highlightFresnel(px.gDotV);
        float3 highlight = actor::highlightColor() * highlightFresnel;
        color = hit.over(color) * wet.darkening(metalness);
        float glow = actor::rimGlow(nvFrostedUnit, height);
        float3 lit = actor::highlighted(frost.albedo(color), highlight);
        float roughWet = wet.smoothing(metalness) * blood.roughness(roughDetail);

        actor::Surface s;
        float3 overlaid = lerp(lit, over.xyz, over.w * glow);
        float3 fuzzy = HeroClothFuzzy.albedo(overlaid, px.viewDir, nvFrostedUnit, nFrosted.z);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.albedo = lerp(fuzzy, overlaid, saturate((s.metal + 1.0) - sampleMap(actor::clothMaskMap, px.uv0.xy).x));
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = actor::emitted(highlight, (hit.emission() + glowBefore) + em.term() * blood.emissionScale()) +
                     glow;
        s.visible = fadeKept(i);
        s.alpha = D.alpha(albedoBase.w, actor::boundsAngle(px.objectPos), i);
        return s;
    }
};
