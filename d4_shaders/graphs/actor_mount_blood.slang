// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' flowing blood (`mount_opaque_alphatest_bloodflow`): the heroes' blood
// layer and iridescence (graphs/actor_hero_blood.slang) on the mount's surface: no
// detail sets, no hit flash and no blood, the vertex colour and the death darkening.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex rows of the blood layer's colour, flow and noise (the translator's, as read).
#ifndef D4_MATTEX_BLOOD_COLOR
#define D4_MATTEX_BLOOD_COLOR 0
#endif
#ifndef D4_MATTEX_BLOOD_FLOW
#define D4_MATTEX_BLOOD_FLOW 0
#endif
#ifndef D4_MATTEX_BLOOD_NOISE
#define D4_MATTEX_BLOOD_NOISE 0
#endif

/// Metal on TEXCOORD12's zw, albedo and AO on 13, the normal on 14's xy, the dye mask on
/// 15's xy, the emissive map on 16's zw, its colour on 17's xy and the iridescence mask on
/// 17's zw; frost on 11's z.
public struct MountBloodFlow : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;
        float2 uvDye = i.texcoord15().xy;

        // The blood layer: its UV dragged along the flow map by time, then distorted by the noise.
        float2 uvLayer = bloodLayerUv(obj, uv0);
        float flow = d4Sample(tex88, d4MatTexTransform(D4_MATTEX_BLOOD_FLOW, uvLayer)).x * 2.0 - 1.0;
        float2 uvFlow = float2(uvLayer.x, ((mat(UVDistortionBloodSpeed) * 0.00999999978) * d4Time()) * flow + uvLayer.y);
        float2 noise = d4SampleWith(tex105, uvNoiseSampler, d4MatTexTransform(D4_MATTEX_BLOOD_NOISE, uvFlow)).xy;
        float2 uvBlood = uvLayer + (noise * 0.200000003 - 0.100000001) * mat(UVDistortionGlobalStrengthBlood);

        // The blood mask (its edge for the normal's lift) and the layer's amounts.
        float maskMap = d4Sample(tex221, uv0.xy).x;
        float edge = saturate(exp2(log2(((maskMap * 1.20000005) * mat(AlphaBrightnessGlobal)) / mat(BloodNormalEdgeBlendThickness)) *
                                   mat(NormalBlendSharpness)));
        float m = saturate(clamp(maskMap, 0.0, 1.0) * 2.0 - 1.0);
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));
        float4 layer = d4Sample(tex107, uvLayer);

        // Normal: the blood's map over the scaled base map, laid over the base where the mask is.
        float2 uvN = HeroBloodLayoutPlain.bloodNormalUv(uv0, d4Time() * mat(BloodFlowScrollSpeedMain));
        float2 bn = d4Sample(tex51, bloodNormalUv(uvN, uvBlood)).xy * 2.0 - 1.0;
        float bz = sqrt(max(1.0 - bn.x * bn.x - bn.y * bn.y, 0.0));
        float2 nb = d4Sample(normal, i.texcoord14().xy).xy * 2.0 - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float k = (layer.x * (1.0 - exp2(log2(1.0 - abs(gDotV)) * 3.0))) * mat(BloodFlowNormalIntensity);
        float ni = mat(NormalIntensity);
        float3 bloodN = normalize(float3(bn.x * k + nb.x * ni, bn.y * k + nb.y * ni, (zb * ni + 1.0) + (bz - 1.0) * k));
        float3 flowN = normalize(normalize(float3(bloodN.xy, bloodN.z * (edge * 2.0 + 1.0))) * length(bloodN));
        float3 n = lerp(float3(nb, zb), flowN, m);

        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nvn = normalize(mul(n, tbn));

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
                      d4Sample(worldDyeMask, i.texcoord17().zw).x;

        // Albedo: the blood's colour over the map, its hue turned or the ramp over it.
        float4 albedoMap = d4Sample(albedo, i.texcoord13().xy);
        float3 bloodColor = d4Sample(tex15, d4MatTexTransform(D4_MATTEX_BLOOD_COLOR, uvBlood)).xyz;
        float3 bloodied = lerp(albedoMap.xyz, bloodColor, m);
        float3 hsv = d4RgbToHsv(bloodied);
        float3 irid = d4HsvToRgb(float3(frac(hsv.x + shift),
                                        (min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)) - hsv.y) * shift + hsv.y, hsv.z));
        float metalMap = d4Sample(metal, i.texcoord12().zw).x;
        float3 hued = lerp(bloodied, irid, ((metalMap - 1.0) * mat(IridescentMetalFactor) + 1.0) * layer.y);
        float rampU = mat(IridescentColorGradientBoost) * shift;
        float3 ramped = lerp(bloodied, d4SampleWith(tex89, rampSampler, float2(rampU, rampU)).xyz, shift);
        float3 iridColor = mat(IridescentColorType) == 1.0 ? ramped : hued;

        // The dye; the roughness and metal lean to the blood's where the layer is.
        float bloodAmount = m * layer.x;
        float4 dyeTex = d4Sample(tex56, uv0.xy);
        float lo = (dyeTex.x - mat(DyeRampLevelsMin)) * 0.5 / (mat(DyeRampLevelsMid) - mat(DyeRampLevelsMin));
        float hi = (dyeTex.x - mat(DyeRampLevelsMid)) * 0.5 / (mat(DyeRampLevelsMax) - mat(DyeRampLevelsMid)) + 0.5;
        float ramp = lerp(lo, hi, dyeTex.x);
        float roughMap = d4Sample(roughness, uv0.xy).x;
        float rough = ((bloodAmount * mat(BloodRoughnessBlend)) * (mat(BloodRoughness) - roughMap)) + roughMap;
        float3 dyed = iridColor;
        float dyedRough = rough;
        uint channel = (d4Sample(tex54, uvDye).x <= 0.0 || !d4DyesOn()) ? 0u : (uint(d4Sample(tex54, uvDye).x * 255.0) >> 5) + 1u;
        if (channel != 0u)
        {
            uint dye = channel - 1u;
            uint row = dye * 3u;
            float t2 = ramp * 2.0;
            if (ramp > 0.5)
                dyed = lerp(d4DyeRamp(row + 1u).xyz, d4DyeRamp(row + 2u).xyz, t2 - 1.0);
            else
                dyed = lerp(d4DyeRamp(row).xyz, d4DyeRamp(row + 1u).xyz, t2);
            dyedRough = saturate(d4DyeRoughness(dye) + rough);
        }

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, i.texcoord16().zw).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? HeroEmissiveMapped.color(i.texcoord17().xy, obj, i)
                                                         : mat(EmissiveColor).xyz;

        // The override colour on the rim, before the vertex colour and the wetness.
        float height = d4BoundsHeight(obj);
        float glow = d4ActorRimGlow(nvn, height);
        float4 over = d4ActorOverrideColor();
        float3 base = lerp(iridColor, dyed, mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.y : 1.0);
        float3 color = lerp(base, emColor, mat(EmissiveColorLerp) * mask + emMap);
        color = lerp(color, over.xyz, over.w * glow);
        float metalBlood = ((bloodAmount * mat(BloodMetalnessBlend)) * (mat(BloodMetalness) - metalMap)) + metalMap;
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.z : metalBlood;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float wetDarken = (saturate(0.800000012 - metalness * 0.24000001) * -0.649999976) * wet + 1.0;
        if (mat(UseVertexColor) > 0.5)
            color = (mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0) * color;
        color = color * wetDarken;

        // Frost: as the mount's, an ice tint and normal.
        float ao = d4Sample(ao, i.texcoord13().zw).x;
        float frostLow = saturate((vertexMask - 0.100000001) * 2.0);
        float frostHigh = exp2(log2(saturate((saturate(vertexMask) - 0.349999994) * 2.0)) * 5.0);
        float frostFine = frostLow * d4Sample(tex46, obj.xy * 1.25).x;
        float frostCoarse = d4Sample(tex46, obj.xy * 2.5).x *
                            saturate(saturate(1.0 - exp2(log2(ao) * 15.0)) * frostHigh + frostHigh);
        float frostBase = d4Sample(tex46, mad(uv0.xy, 2.0, d4FrostScroll())).x;
        float frost = d4ActorSurfaceState().y *
                      saturate(frostBase * (frostCoarse + frostLow * 0.699999988 * (frostFine * frostFine)) *
                               saturate(exp2(log2(d4BoundsAt(obj, 2) * 1.25) * 10.0)));
        float2 ice = d4Sample(tex49, obj.xy * 3.0).xy;
        float2 iceN = ice * 2.0 - 1.0;
        float3 nf = float3(frost * ((-0.200000003 - n.x) + ice.x * 0.400000006) + n.x,
                           frost * ((-0.200000003 - n.y) + ice.y * 0.400000006) + n.y,
                           frost * ((1.0 - n.z) + (sqrt(max(1.0 - iceN.x * iceN.x - iceN.y * iceN.y, 0.0)) - 1.0) * 0.200000003) + n.z);
        color = lerp(color, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));

        // Dead: darker over the darkening's duration, unless held off (row 59's x).
        float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
        float death = saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - floor(saturate(d4Bloodiness() * 10000.0)));
        float metalSat = saturate(metalness * 1.20000005);

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = lerp(dyedRough * (wet * (metalness * 0.0840000138 - 0.280000031) + 1.0), 0.800000012, frost);
        s.metal = metalSat - metalSat * frost;
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nf, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier) + glow) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color1().x >= d4DitherThreshold(i.position().xy);
        s.alpha = albedoMap.w;
        return s;
    }
};
