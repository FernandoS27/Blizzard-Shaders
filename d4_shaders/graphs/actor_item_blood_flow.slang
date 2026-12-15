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
        float4 t = i.viewTangent();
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
        float edge = saturate(exp2(log2(((maskMap * 1.20000005) * mat(AlphaBrightnessGlobal)) / mat(BloodNormalEdgeBlendThickness)) *
                                   mat(NormalBlendSharpness)));
        float m = saturate(clamp(maskMap, 0.0, 1.0) * 2.0 - 1.0);
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));
        float4 layer = d4Sample(tex107, uvLayer);

        // Normal: the blood's map over the scaled base map, laid over the base where the
        // mask is, then the detail sets' (the third in the item's order).
        float2 uvN = HeroBloodLayoutPlain.bloodNormalUv(uv0, d4Time() * mat(BloodFlowScrollSpeedMain));
        float2 bn = d4Sample(tex51, bloodNormalUv(uvN, uvBlood)).xy * 2.0 - 1.0;
        float bz = sqrt(max(1.0 - bn.x * bn.x - bn.y * bn.y, 0.0));
        float2 nb = d4Sample(normal, uvDetails.xy).xy * 2.0 - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float k = (layer.x * (1.0 - exp2(log2(1.0 - abs(gDotV)) * 3.0))) * mat(BloodFlowNormalIntensity);
        float ni = mat(NormalIntensity);
        float3 bloodN = normalize(float3(bn.x * k + nb.x * ni, bn.y * k + nb.y * ni, (zb * ni + 1.0) + (bz - 1.0) * k));
        float3 flowN = normalize(normalize(float3(bloodN.xy, bloodN.z * (edge * 2.0 + 1.0))) * length(bloodN));
        float3 nbase = lerp(float3(nb, zb), flowN, m);

        uint set = uint(d4DetailSetOfChannel(d4DyeChannel(d4Sample(tex54, uvDetails2.zw).x)));
        float d1 = set == 1u ? 1.0 : 0.0, d2 = set == 2u ? 1.0 : 0.0, d3 = set == 3u ? 1.0 : 0.0;
        float2 n1 = d4Sample(tex212, uvDetails.zw).xy * 2.0 - 1.0;
        float2 n2 = d4Sample(tex213, uvDetails2.xy).xy * 2.0 - 1.0;
        float2 n3 = d4Sample(tex214, i.texcoord14().xy).xy * 2.0 - 1.0;
        float z1 = (sqrt(max(1.0 - n1.x * n1.x - n1.y * n1.y, 0.0)) - 1.0) * d1 + 1.0;
        float z2 = (sqrt(max(1.0 - n2.x * n2.x - n2.y * n2.y, 0.0)) - 1.0) * d2 + 1.0;
        float z3 = (sqrt(max(1.0 - n3.x * n3.x - n3.y * n3.y, 0.0)) - 1.0) * d3 + 1.0;
        float k1 = d1 * mat(NormalIntensityDetailMap1);
        float3 a = float3(nbase.x * z1 + k1 * n1.x * nbase.z, nbase.y * z1 + k1 * n1.y * nbase.z, nbase.z * z1);
        float ra = rsqrt(dot(a, a));
        float za = ra * a.z;
        float k2 = d2 * mat(NormalIntensityDetailMap2);
        float3 b = float3((a.x * z2) * ra + k2 * n2.x * za, (a.y * z2) * ra + k2 * n2.y * za, za * z2);
        float rb = rsqrt(dot(b, b));
        float zb2 = b.z * rb;
        float k3 = mat(NormalIntensityDetailMap3) * d3;
        float3 c = float3((rb * z3) * b.x + k3 * n3.x * zb2, (rb * z3) * b.y + k3 * n3.y * zb2, zb2 * z3);
        float3 n = c * rsqrt(dot(c, c));

        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);
        float3 nvn = normalize(nv);

        // The hit flash's fresnel, the mapped normal leaning the geometric one by the influence.
        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

        // The iridescence: a band of a fresnel on the base normal map leant toward the
        // vertex normal, where its mask is.
        float inverse = saturate(ceil(mat(IridescentFresnelInverse)));
        float power = (0.330000013 / mat(IridescentFresnelPower) - mat(IridescentFresnelPower)) * inverse +
                      mat(IridescentFresnelPower);
        float3 nvBase = mul(float3(nb, zb), tbn);
        float3 nIrid = (g - nvBase) * mat(FresnelVertexNormalInfluence) + nvBase;
        float fresnel = saturate(exp2(log2(1.0 - dot(v, normalize(nIrid))) * power));
        fresnel = (fresnel * -2.0 + 1.0) * inverse + fresnel;
        float cut = 1.0 - mat(IridescenceCutoff);
        float bandEdge = cut * 0.5 * mat(IridescenceCutoffContrast);
        float width = (1.0 - mat(IridescenceCutoffContrast)) * cut;
        float bandLo = heroSmooth01(saturate(((-1.0 - bandEdge) + fresnel) / width));
        float bandHi = heroSmooth01(saturate((((bandEdge - 1.0) + width) + fresnel) / width));
        float shift = ((mat(IridescenceIntensity) * mat(IridescentFresnelSlope)) * (bandHi - bandLo)) *
                      d4Sample(worldDyeMask, i.texcoord16().zw).x;

        // Albedo: the blood's colour over the map by the mask; its hue turned or the ramp over it.
        float4 albedoMap = d4Sample(albedo, i.texcoord11().xy);
        float3 bloodColor = d4Sample(tex15, d4MatTexTransform(D4_MATTEX_BLOOD_COLOR, uvBlood)).xyz;
        float3 bloodied = lerp(albedoMap.xyz, bloodColor, m);
        float3 hsv = d4RgbToHsv(bloodied);
        float3 irid = d4HsvToRgb(float3(frac(hsv.x + shift),
                                        (min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)) - hsv.y) * shift + hsv.y, hsv.z));
        float metalMap = d4Sample(metal, i.texcoord10().zw).x;
        float3 hued = lerp(bloodied, irid, ((metalMap - 1.0) * mat(IridescentMetalFactor) + 1.0) * layer.y);
        float rampU = mat(IridescentColorGradientBoost) * shift;
        float3 ramped = lerp(bloodied, d4SampleWith(tex89, rampSampler, float2(rampU, rampU)).xyz, shift);
        float3 iridColor = mat(IridescentColorType) == 1.0 ? ramped : hued;
        float bloodAmount = m * layer.x;

        // Emission: the mask, the fresnel-weighted map and the colour.
        float emMask = d4Sample(tex86, uv0.xy).x;
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, i.texcoord15().zw).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))
                                                            : i.texcoord16().xy;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
        float highlightFresnel = exp2(log2(1.0 - gDotV) * hf.y);
        float metalBlood = ((bloodAmount * mat(BloodMetalnessBlend)) * (mat(BloodMetalness) - metalMap)) + metalMap;
        float metalness = metalBlood - metalBlood * blood;
        float glow = d4ActorRimGlow(nvn, d4BoundsHeight(obj));
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        float4 over = d4ActorOverrideColor();

        // Albedo: toward the emissive colour, then blood, the override colour on the rim,
        // the hit flash's tint and colour, and the highlight.
        float3 color = lerp(iridColor, emColor, mat(EmissiveColorLerp) * emMask + emMap);
        color = lerp(color, mat(BloodColor).xyz, blood);
        color = lerp(color, over.xyz, over.w * glow);
        float flashMix = saturate(flashBoosted);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float emission = ((((mat(EmissiveTextureMultiplier) * (emMask + emMap)) * mat(EmissiveMultiplier)) *
                               (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017) +
                           glow) +
                          proximity * flashBoosted +
                          d4LumaRec709(d4HighlightColor()) * highlightFresnel) /
                         d4Exposure(tex151, exposureSampler);
        float3 lit = ((((tinted - color) + (flashColor - tinted) * flashMix) * proximity) + color) +
                     (d4HighlightColor() * highlightFresnel) * d4HighlightAlbedoWeight();

        // A hostile player's item: red toward the rim and with its glow.
        float rim = 1.0 - abs(gDotV);
        float rim2 = rim * rim;
        float pvp = saturate(rim2 + emission * mat(PvPEmissiveTintFactor)) * d4PvpTint();

        // The roughness leans to the blood's where the layer is, after the detail sets'.
        float roughMap = d4Sample(roughness, uv0.xy).x;
        float roughDetail = saturate(((((d4Sample(tex218, uvDetails.zw).x * 2.0 - 1.0) * d1) * mat(RoughnessIntensityDetailMap1) +
                                       ((d4Sample(tex219, uvDetails2.xy).x * 2.0 - 1.0) * d2) * mat(RoughnessIntensityDetailMap2)) +
                                      roughMap) +
                                     ((d4Sample(tex220, i.texcoord14().xy).x * 2.0 - 1.0) * d3) * mat(RoughnessIntensityDetailMap3) +
                                     (bloodAmount * mat(BloodRoughnessBlend)) * (mat(BloodRoughness) - roughMap));
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));

        D4ActorSurface s;
        s.metal = saturate(metalness * 1.20000005);
        s.albedo = lerp(lit, float3(0.5, 0.00999999978, 0.00999999978), pvp);
        s.roughness = lerp(roughDetail, 0.100000001, blood) * (wet * (metalness * 0.180000007 - 0.600000024) + 1.0);
        s.ao = d4Sample(ao, uvDetails.xy).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = mat(PvPGlowIntensity) * rim2 * d4PvpTint() + emission;
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = albedoMap.w;
        return s;
    }
};
