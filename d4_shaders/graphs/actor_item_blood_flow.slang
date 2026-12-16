// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The items' flowing blood (`item_opaque_pbr_bloodFlow`): the heroes' blood layer and
// iridescence (graphs/actor_hero_blood.slang) on the item surface: no dyes, frost or
// character fresnel; the item's hit flash, highlight and hostile tint.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif
#ifndef D4_MATTEX_BLOOD_COLOR
#define D4_MATTEX_BLOOD_COLOR 0
#endif
#ifndef D4_MATTEX_BLOOD_FLOW
#define D4_MATTEX_BLOOD_FLOW 0
#endif
#ifndef D4_MATTEX_BLOOD_NOISE
#define D4_MATTEX_BLOOD_NOISE 0
#endif

/// Metal on TEXCOORD10's zw, albedo on 11's xy, the normal and AO on 12's xy, the detail
/// sets on 12's zw, 13's xy and 14's xy (the dye mask on 13's zw), the emissive map on 15's
/// zw, its colour on 16's xy and the iridescence mask on 16's zw.
public struct ItemBloodFlow : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvDetails = i.texcoord12(), uvDetails2 = i.texcoord13();

        // The blood layer: its UV dragged along the flow map by time, then distorted by the noise.
        float2 uvLayer = bloodLayerUv(obj, uv0);
        float flow = d4Sample(tex88, d4MatTexTransform(D4_MATTEX_BLOOD_FLOW, uvLayer)).x * 2.0 - 1.0;
        float2 uvFlow = float2(uvLayer.x, ((mat(UVDistortionBloodSpeed) * 0.00999999978) * d4Time()) * flow + uvLayer.y);
        float2 noise = d4SampleWith(tex105, uvNoiseSampler, d4MatTexTransform(D4_MATTEX_BLOOD_NOISE, uvFlow)).xy;
        float2 uvBlood = uvLayer + (noise * 0.200000003 - 0.100000001) * mat(UVDistortionGlobalStrengthBlood);

        // The blood mask (its edge for the normal's lift), and the layer's amount (x) and
        // the iridescence's (y).
        float maskMap = d4Sample(tex221, uv0.xy).x;
        float edge = saturate(d4Pow(((maskMap * 1.20000005) * mat(AlphaBrightnessGlobal)) / mat(BloodNormalEdgeBlendThickness), mat(NormalBlendSharpness)));
        float bloodMask = saturate(clamp(maskMap, 0.0, 1.0) * 2.0 - 1.0);
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));
        float4 layer = d4Sample(tex107, uvLayer);

        // Normal: the blood's map over the scaled base map, laid over the base where the
        // mask is, then the detail sets' (the third in the item's order).
        float2 uvN = HeroBloodLayoutPlain.bloodNormalUv(uv0, d4Time() * mat(BloodFlowScrollSpeedMain));
        float2 bloodXy = d4Sample(tex51, bloodNormalUv(uvN, uvBlood)).xy * 2.0 - 1.0;
        float bloodZ = d4NormalZ(bloodXy);
        float2 baseXy = d4Sample(normal, uvDetails.xy).xy * 2.0 - 1.0;
        float baseZ = d4NormalZ(baseXy);
        float bloodStrength = (layer.x * (1.0 - d4Pow(1.0 - abs(gDotV), 3.0))) * mat(BloodFlowNormalIntensity);
        float intensity = mat(NormalIntensity);
        float3 bloodN = normalize(float3(bloodXy.x * bloodStrength + baseXy.x * intensity,
                                         bloodXy.y * bloodStrength + baseXy.y * intensity,
                                         (baseZ * intensity + 1.0) + (bloodZ - 1.0) * bloodStrength));
        float3 flowN = normalize(normalize(float3(bloodN.xy, bloodN.z * (edge * 2.0 + 1.0))) * length(bloodN));
        float3 baseN = lerp(float3(baseXy, baseZ), flowN, bloodMask);

        D4DetailSets sets = D4DetailSets(uvDetails2.zw, uvDetails.zw, uvDetails2.xy, i.texcoord14().xy);
        float3 n = sets.laidSecondStepwise(baseN);

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);
        float3 nvUnit = normalize(nv);

        float flash = d4HitFlashFresnel(nv, g, vd);

        // The iridescence: a band of a fresnel on the base normal map leant toward the
        // vertex normal, where its mask is.
        float inverse = d4Switch(mat(IridescentFresnelInverse));
        float power = d4IridescentPower(mat(IridescentFresnelPower), inverse);
        float3 nvBase = mul(float3(baseXy, baseZ), tbn);
        float3 nIrid = (g - nvBase) * mat(FresnelVertexNormalInfluence) + nvBase;
        float fresnel = saturate(d4Pow(1.0 - dot(v, normalize(nIrid)), power));
        fresnel = d4InvertBy(fresnel, inverse);
        float cut = 1.0 - mat(IridescenceCutoff);
        float bandEdge = cut * 0.5 * mat(IridescenceCutoffContrast);
        float width = (1.0 - mat(IridescenceCutoffContrast)) * cut;
        float bandLo = d4SmoothCurve(saturate(((-1.0 - bandEdge) + fresnel) / width));
        float bandHi = d4SmoothCurve(saturate((((bandEdge - 1.0) + width) + fresnel) / width));
        float shift = ((mat(IridescenceIntensity) * mat(IridescentFresnelSlope)) * (bandHi - bandLo)) *
                      d4Sample(worldDyeMask, i.texcoord16().zw).x;

        // Albedo: the blood's colour over the map by the mask; its hue turned or the ramp over it.
        float4 albedoMap = d4Sample(albedo, i.texcoord11().xy);
        float3 bloodColor = d4Sample(tex15, d4MatTexTransform(D4_MATTEX_BLOOD_COLOR, uvBlood)).xyz;
        float3 bloodied = lerp(albedoMap.xyz, bloodColor, bloodMask);
        float3 hsv = d4RgbToHsv(bloodied);
        float3 irid = d4HsvToRgb(float3(frac(hsv.x + shift),
                                        (min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)) - hsv.y) * shift + hsv.y, hsv.z));
        float metalMap = d4Sample(metal, i.texcoord10().zw).x;
        float3 hued = lerp(bloodied, irid, ((metalMap - 1.0) * mat(IridescentMetalFactor) + 1.0) * layer.y);
        float rampU = mat(IridescentColorGradientBoost) * shift;
        float3 ramped = lerp(bloodied, d4SampleWith(tex89, rampSampler, float2(rampU, rampU)).xyz, shift);
        float3 iridColor = mat(IridescentColorType) == 1.0 ? ramped : hued;
        float bloodAmount = bloodMask * layer.x;

        // Emission: the mask, the fresnel-weighted map and the colour.
        float emMask = d4Sample(tex86, uv0.xy).x;
        float emMap = d4ActorEmissiveMap(i.texcoord15().zw, gDotV);
        float3 emColor = d4ActorEmissiveColor(obj, i.texcoord16().xy, D4_MATTEX_EMISSIVE);

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float4 hitFlash = d4HitFlash();
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float highlightFresnel = d4Pow(1.0 - gDotV, hitFlash.y);
        float metalBlood = ((bloodAmount * mat(BloodMetalnessBlend)) * (mat(BloodMetalness) - metalMap)) + metalMap;
        float metalness = metalBlood - metalBlood * blood;
        float glow = d4ActorRimGlow(nvUnit, d4BoundsHeight(obj));
        float4 overrideColor = d4ActorOverrideColor();

        // Albedo: toward the emissive colour, then blood, the override colour on the rim,
        // the hit flash's tint and colour, and the highlight.
        float3 color = lerp(iridColor, emColor, mat(EmissiveColorLerp) * emMask + emMap);
        color = lerp(color, mat(BloodColor).xyz, blood);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float emission = d4ItemEmission(emMask + emMap, blood, glow, hit, highlightFresnel);
        float3 lit = hit.over(color) +
                     (d4HighlightColor() * highlightFresnel) * d4HighlightAlbedoWeight();

        // A hostile player's item: red toward the rim and with its glow.
        float rim = 1.0 - abs(gDotV);
        float rimSq = rim * rim;
        float pvp = saturate(rimSq + emission * mat(PvPEmissiveTintFactor)) * d4PvpTint();

        // The roughness leans to the blood's where the layer is, after the detail sets'.
        float roughMap = d4Sample(roughness, uv0.xy).x;
        float roughDetail =
            saturate(((sets.rough1() + sets.rough2()) + roughMap) + sets.rough3() +
                     (bloodAmount * mat(BloodRoughnessBlend)) * (mat(BloodRoughness) - roughMap));
        float wet = d4ActorWetness();

        D4ActorSurface s;
        s.metal = d4BoostedMetal(metalness);
        s.albedo = d4PvpTinted(lit, pvp);
        s.roughness = d4BloodiedRoughness(roughDetail, blood) * d4WetRoughnessItem(metalness, wet);
        s.ao = d4Sample(ao, uvDetails.xy).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = mat(PvPGlowIntensity) * rimSq * d4PvpTint() + emission;
        s.visible = d4FadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
