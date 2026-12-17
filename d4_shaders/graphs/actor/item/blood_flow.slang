// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The items' flowing blood (`item_opaque_pbr_bloodFlow`): the heroes' blood layer and
// iridescence (graphs/actor/hero/blood.slang) on the item surface: no dyes, frost or
// character fresnel; the item's hit flash, highlight and hostile tint.

#include "prelude.slangh"

struct ItemBloodFlowUvs
{
    float2 metal, albedo, ao, normal, detail1, detail2, dyeMask, detail3, emissive, emissiveColor;
    float2 worldDyeMask;
    [ForceInline] __init(Interpolants i)
    {
        metal = i.texcoord10().zw;
        albedo = i.texcoord11().xy;
        split(i.texcoord12(), ao, detail1);
        normal = i.texcoord12().xy;
        split(i.texcoord13(), detail2, dyeMask);
        detail3 = i.texcoord14().xy;
        emissive = i.texcoord15().zw;
        split(i.texcoord16(), emissiveColor, worldDyeMask);
    }
};

/// Metal on TEXCOORD10's zw, albedo on 11's xy, the normal and AO on 12's xy, the detail
/// sets on 12's zw, 13's xy and 14's xy (the dye mask on 13's zw), the emissive map on 15's
/// zw, its colour on 16's xy and the iridescence mask on 16's zw.
public struct ItemBloodFlow : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        ItemBloodFlowUvs uv = ItemBloodFlowUvs(i);
        actor::Pixel px = actor::Pixel(i);

        // The blood layer: its UV dragged along the flow map by time, then distorted by the noise.
        float2 uvLayer = actor::bloodLayerUv(px.objectPos, px.uv0);
        float flow = toSigned(sampleMap(flowMap, matTexTransform(D4_MATTEX_BLOOD_FLOW, uvLayer)).x);
        float2 uvFlow = float2(uvLayer.x, ((mat(UVDistortionBloodSpeed) * kBloodFlowSpeedScale) * scene::time()) *
                               flow + uvLayer.y);
        float2 noise = sampleMapWith(actor::distortionMap, uvNoiseSampler,
                                     matTexTransform(D4_MATTEX_BLOOD_NOISE, uvFlow)).xy;
        float2 uvBlood = uvLayer + (noise * kBloodFlowNoiseSpread - kBloodFlowNoiseHalf) *
                         mat(UVDistortionGlobalStrengthBlood);

        // The blood mask (its edge for the normal's lift), and the layer's amount (x) and
        // the iridescence's (y).
        float maskMap = sampleMap(actor::bloodMaskMap, px.uv0.xy).x;
        float edge =
            saturate(powExp2(((maskMap * kBloodFlowMaskGain) * mat(AlphaBrightnessGlobal)) /
                             mat(BloodNormalEdgeBlendThickness), mat(NormalBlendSharpness)));
        float bloodMask = saturate(toSigned(clamp(maskMap, 0.0, 1.0)));
        float4 layer = sampleMap(actor::bloodLayerMap, uvLayer);

        // Normal: the blood's map over the scaled base map, laid over the base where the
        // mask is, then the detail sets' (the third in the item's order).
        float2 uvN = HeroBloodLayoutPlain.bloodNormalUv(px.uv0, scene::time() * mat(BloodFlowScrollSpeedMain));
        float2 bloodXy = toSigned(sampleMap(actor::bloodNormalMap, actor::bloodNormalUv(uvN, uvBlood)).xy);
        float bloodZ = normalZ(bloodXy);
        float2 baseXy = toSigned(sampleMap(normal, uv.normal).xy);
        float baseZ = normalZ(baseXy);
        float bloodStrength = (layer.x * (1.0 - powExp2(1.0 - abs(px.gDotV), kFlowFacingPower))) *
                              mat(BloodFlowNormalIntensity);
        float intensity = mat(NormalIntensity);
        float3 bloodN = normalize(float3(bloodXy.x * bloodStrength + baseXy.x * intensity,
                                         bloodXy.y * bloodStrength + baseXy.y * intensity,
                                         (baseZ * intensity + 1.0) + (bloodZ - 1.0) * bloodStrength));
        float3 flowN = normalize(normalize(float3(bloodN.xy, bloodN.z * (edge * 2.0 + 1.0))) * length(bloodN));
        float3 baseN = lerp(float3(baseXy, baseZ), flowN, bloodMask);

        actor::DetailSets sets = actor::DetailSets(uv.dyeMask, uv.detail1, uv.detail2, uv.detail3);
        float3 n = sets.laidSecondStepwise(baseN);

        float3 viewNormal = mul(n, px.tbn);
        float3 unitViewNormal = normalize(viewNormal);

        // The iridescence: a band of a fresnel on the base normal map leant toward the
        // vertex normal, where its mask is.
        float inverse = asSwitch(mat(IridescentFresnelInverse));
        float power = actor::iridescentPower(mat(IridescentFresnelPower), inverse);
        float3 nvBase = mul(float3(baseXy, baseZ), px.tbn);
        float3 nIrid = (px.geomNormal - nvBase) * mat(FresnelVertexNormalInfluence) + nvBase;
        float fresnel = saturate(powExp2(1.0 - dot(px.viewVec, normalize(nIrid)), power));
        fresnel = invertBy(fresnel, inverse);
        float cut = 1.0 - mat(IridescenceCutoff);
        float bandEdge = cut * 0.5 * mat(IridescenceCutoffContrast);
        float width = (1.0 - mat(IridescenceCutoffContrast)) * cut;
        float bandLo = smoothCurve(saturate(((-1.0 - bandEdge) + fresnel) / width));
        float bandHi = smoothCurve(saturate((((bandEdge - 1.0) + width) + fresnel) / width));
        float shift = ((mat(IridescenceIntensity) * mat(IridescentFresnelSlope)) * (bandHi - bandLo)) *
                      sampleMap(worldDyeMask, uv.worldDyeMask).x;

        // Albedo: the blood's colour over the map by the mask; its hue turned or the ramp over it.
        float4 albedoMap = sampleMap(albedo, uv.albedo);
        float3 bloodColor = sampleMap(actor::bloodColorMap, matTexTransform(D4_MATTEX_BLOOD_COLOR, uvBlood)).xyz;
        float3 bloodied = lerp(albedoMap.xyz, bloodColor, bloodMask);
        float3 hsv = rgbToHsv(bloodied);
        float3 irid = hsvToRgb(float3(frac(hsv.x + shift),
                                        (min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)) - hsv.y) * shift +
                                            hsv.y, hsv.z));
        float metalMap = sampleMap(metal, uv.metal).x;
        float3 hued = lerp(bloodied, irid, ((metalMap - 1.0) * mat(IridescentMetalFactor) + 1.0) * layer.y);
        float rampU = mat(IridescentColorGradientBoost) * shift;
        float3 ramped = lerp(bloodied, sampleMapWith(actor::colorRampMap, rampSampler, float2(rampU, rampU)).xyz,
                             shift);
        float3 iridColor = mat(IridescentColorType) == IridescentColor.Ramp ? ramped : hued;
        float bloodAmount = bloodMask * layer.x;

        // Emission: the mask, the fresnel-weighted map and the colour.
        float emMask = sampleMap(emissiveMaskMap, px.uv0.xy).x;
        float emMap = actor::emissiveMap(uv.emissive, px.gDotV);
        float3 emColor = actor::emissiveColor(px.objectPos, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        actor::Blood blood = px.blood();
        float4 hitFlash = actor::hitFlash();
        actor::HitFlash hit = px.hit(viewNormal);
        float highlightFresnel = powExp2(1.0 - px.gDotV, hitFlash.y);
        float metalBlood = ((bloodAmount * mat(BloodMetalnessBlend)) * (mat(BloodMetalness) - metalMap)) + metalMap;
        float metalness = metalBlood - metalBlood * blood.cover;
        float glow = actor::rimGlow(unitViewNormal, actor::boundsHeight(px.objectPos));
        float4 overrideColor = actor::overrideColor();

        // Albedo: toward the emissive colour, then blood, the override colour on the rim,
        // the hit flash's tint and colour, and the highlight.
        float3 color = lerp(iridColor, emColor, mat(EmissiveColorLerp) * emMask + emMap);
        color = blood.albedo(color);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float emission = actor::itemEmission(emMask + emMap, blood, glow, hit, highlightFresnel);
        float3 lit = hit.over(color) +
                     (actor::highlightColor() * highlightFresnel) * actor::highlightAlbedoWeight();

        // A hostile player's item: red toward the rim and with its glow.
        float rim = 1.0 - abs(px.gDotV);
        float rimSq = rim * rim;
        float pvp = saturate(rimSq + emission * mat(PvPEmissiveTintFactor)) * actor::pvpTint();

        // The roughness leans to the blood's where the layer is, after the detail sets'.
        float roughMap = sampleMap(roughness, px.uv0.xy).x;
        float roughDetail =
            saturate(((sets.rough1() + sets.rough2()) + roughMap) + sets.rough3() +
                     (bloodAmount * mat(BloodRoughnessBlend)) * (mat(BloodRoughness) - roughMap));
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Item);

        actor::Surface s;
        s.metal = boostedMetal(metalness);
        s.albedo = actor::pvpTinted(lit, pvp);
        s.roughness = blood.roughness(roughDetail) * wet.smoothing(metalness);
        s.ao = sampleMap(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = mat(PvPGlowIntensity) * rimSq * actor::pvpTint() + emission;
        s.visible = fadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
