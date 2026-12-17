// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' flowing blood (`mount_opaque_alphatest_bloodflow`): the heroes' blood
// layer and iridescence (graphs/actor/hero/blood.slang) on the mount's surface: no
// detail sets, no hit flash and no blood, the vertex colour and the death darkening.

#include "prelude.slangh"

struct MountBloodFlowUvs
{
    float vertexMask;
    float2 metal, albedo, ao, normal, dyeMask, emissive, emissiveColor, worldDyeMask;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        metal = i.texcoord12().zw;
        split(i.texcoord13(), albedo, ao);
        normal = i.texcoord14().xy;
        dyeMask = i.texcoord15().xy;
        emissive = i.texcoord16().zw;
        split(i.texcoord17(), emissiveColor, worldDyeMask);
    }
};

/// Metal on TEXCOORD12's zw, albedo and AO on 13, the normal on 14's xy, the dye mask on
/// 15's xy, the emissive map on 16's zw, its colour on 17's xy and the iridescence mask on
/// 17's zw; frost on 11's z.
public struct MountBloodFlow : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MountBloodFlowUvs uv = MountBloodFlowUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = uv.vertexMask;
        float2 uvDye = uv.dyeMask;

        // The blood layer: its UV dragged along the flow map by time, then distorted by the noise.
        float2 uvLayer = actor::bloodLayerUv(px.objectPos, px.uv0);
        float flow = toSigned(sampleMap(flowMap, matTexTransform(D4_MATTEX_BLOOD_FLOW, uvLayer)).x);
        float2 uvFlow = float2(uvLayer.x, ((mat(UVDistortionBloodSpeed) * kBloodFlowSpeedScale) * scene::time()) *
                               flow + uvLayer.y);
        float2 noise = sampleMapWith(actor::distortionMap, uvNoiseSampler,
                                     matTexTransform(D4_MATTEX_BLOOD_NOISE, uvFlow)).xy;
        float2 uvBlood = uvLayer + (noise * kBloodFlowNoiseSpread - kBloodFlowNoiseHalf) *
                         mat(UVDistortionGlobalStrengthBlood);

        // The blood mask (its edge for the normal's lift) and the layer's amounts.
        float maskMap = sampleMap(actor::bloodMaskMap, px.uv0.xy).x;
        float edge =
            saturate(powExp2(((maskMap * kBloodFlowMaskGain) * mat(AlphaBrightnessGlobal)) /
                             mat(BloodNormalEdgeBlendThickness),
                                    mat(NormalBlendSharpness)));
        float m = saturate(toSigned(clamp(maskMap, 0.0, 1.0)));
        float4 layer = sampleMap(actor::bloodLayerMap, uvLayer);

        // Normal: the blood's map over the scaled base map, laid over the base where the mask is.
        float2 uvN = HeroBloodLayoutPlain.bloodNormalUv(px.uv0, scene::time() * mat(BloodFlowScrollSpeedMain));
        float2 bn = toSigned(sampleMap(actor::bloodNormalMap, actor::bloodNormalUv(uvN, uvBlood)).xy);
        float bz = normalZ(bn);
        float2 baseXy = toSigned(sampleMap(normal, uv.normal).xy);
        float baseZ = normalZ(baseXy);
        float k = (layer.x * (1.0 - powExp2(1.0 - abs(px.gDotV), kFlowFacingPower))) * mat(BloodFlowNormalIntensity);
        float ni = mat(NormalIntensity);
        float3 bloodN =
            normalize(float3(bn.x * k + baseXy.x * ni, bn.y * k + baseXy.y * ni, (baseZ * ni + 1.0) + (bz - 1.0) * k));
        float3 flowN = normalize(normalize(float3(bloodN.xy, bloodN.z * (edge * 2.0 + 1.0))) * length(bloodN));
        float3 n = lerp(float3(baseXy, baseZ), flowN, m);

        float3 nvn = normalize(mul(n, px.tbn));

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

        // Albedo: the blood's colour over the map, its hue turned or the ramp over it.
        float4 albedoMap = sampleMap(albedo, uv.albedo);
        float3 bloodColor = sampleMap(actor::bloodColorMap, matTexTransform(D4_MATTEX_BLOOD_COLOR, uvBlood)).xyz;
        float3 bloodied = lerp(albedoMap.xyz, bloodColor, m);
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

        // The dye; the roughness and metal lean to the blood's where the layer is.
        float bloodAmount = m * layer.x;
        float roughMap = sampleMap(roughness, px.uv0.xy).x;
        actor::Dye dye = actor::Dye(px.uv0.xy, sampleMap(dyeMaskMap, uvDye).x, iridColor,
                                    ((bloodAmount * mat(BloodRoughnessBlend)) * (mat(BloodRoughness) - roughMap)) +
                                    roughMap);

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy).x;
        float emMap = actor::emissiveMap(uv.emissive, px.gDotV);
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ?
                         HeroEmissiveMapped.color(uv.emissiveColor, px.objectPos, i) : mat(EmissiveColor).xyz;

        // The override colour on the rim, before the vertex colour and the wetness.
        float height = actor::boundsHeight(px.objectPos);
        actor::Rim rim = actor::Rim(actor::rimGlow(nvn, height));
        float3 base = dye.over(iridColor);
        float3 color = lerp(base, emColor, mat(EmissiveColorLerp) * mask + emMap);
        color = rim.over(color);
        float metalBlood = ((bloodAmount * mat(BloodMetalnessBlend)) * (mat(BloodMetalness) - metalMap)) + metalMap;
        float metalness = matOn(UsesDyeOpacityPackedTexture) ? dye.tex.z : metalBlood;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        // Frost: as the mount's, an ice tint and normal.
        float ao = sampleMap(ao, uv.ao).x;
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));
        float3 frostNormal = frost.normal(n, px.objectPos);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(px.gDotV);

        // Dead: darker over the darkening's duration, unless held off (row 59's x).
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(dye.roughness * wet.smoothing(metalness));
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(frostNormal, px.tbn);
        s.emission = actor::emitted(highlight, (mat(EmissiveTextureMultiplier) * (mask + emMap)) *
                                    mat(EmissiveMultiplier) + rim.glow);
        s.visible = fadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
