// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' flowing blood (`mount_opaque_alphatest_bloodflow`): the heroes' blood
// layer and iridescence (graphs/actor_hero_blood.slang) on the mount's surface: no
// detail sets, no hit flash and no blood, the vertex colour and the death darkening.

implementing d4_shaders;
using namespace diablo4;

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
public struct MountBloodFlow : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;
        float2 uvDye = i.texcoord15().xy;

        // The blood layer: its UV dragged along the flow map by time, then distorted by the noise.
        float2 uvLayer = bloodLayerUv(objectPos, uv0);
        float flow = sampleMap(tex88, matTexTransform(D4_MATTEX_BLOOD_FLOW, uvLayer)).x * 2.0 - 1.0;
        float2 uvFlow = float2(uvLayer.x, ((mat(UVDistortionBloodSpeed) * 0.00999999978) * scene::time()) * flow + uvLayer.y);
        float2 noise = sampleMapWith(tex105, uvNoiseSampler, matTexTransform(D4_MATTEX_BLOOD_NOISE, uvFlow)).xy;
        float2 uvBlood = uvLayer + (noise * 0.200000003 - 0.100000001) * mat(UVDistortionGlobalStrengthBlood);

        // The blood mask (its edge for the normal's lift) and the layer's amounts.
        float maskMap = sampleMap(tex221, uv0.xy).x;
        float edge = saturate(powExp2(((maskMap * 1.20000005) * mat(AlphaBrightnessGlobal)) / mat(BloodNormalEdgeBlendThickness),
                                    mat(NormalBlendSharpness)));
        float m = saturate(clamp(maskMap, 0.0, 1.0) * 2.0 - 1.0);
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));
        float4 layer = sampleMap(tex107, uvLayer);

        // Normal: the blood's map over the scaled base map, laid over the base where the mask is.
        float2 uvN = HeroBloodLayoutPlain.bloodNormalUv(uv0, scene::time() * mat(BloodFlowScrollSpeedMain));
        float2 bn = sampleMap(tex51, bloodNormalUv(uvN, uvBlood)).xy * 2.0 - 1.0;
        float bz = normalZ(bn);
        float2 baseXy = sampleMap(normal, i.texcoord14().xy).xy * 2.0 - 1.0;
        float baseZ = normalZ(baseXy);
        float k = (layer.x * (1.0 - powExp2(1.0 - abs(gDotV), 3.0))) * mat(BloodFlowNormalIntensity);
        float ni = mat(NormalIntensity);
        float3 bloodN = normalize(float3(bn.x * k + baseXy.x * ni, bn.y * k + baseXy.y * ni, (baseZ * ni + 1.0) + (bz - 1.0) * k));
        float3 flowN = normalize(normalize(float3(bloodN.xy, bloodN.z * (edge * 2.0 + 1.0))) * length(bloodN));
        float3 n = lerp(float3(baseXy, baseZ), flowN, m);

        float3x3 tbn = i.tangentFrame();
        float3 nvn = normalize(mul(n, tbn));

        // The iridescence: a band of a fresnel on the base normal map leant toward the
        // vertex normal, where its mask is.
        float inverse = asSwitch(mat(IridescentFresnelInverse));
        float power = actor::iridescentPower(mat(IridescentFresnelPower), inverse);
        float3 nvBase = mul(float3(baseXy, baseZ), tbn);
        float3 nIrid = (geomNormal - nvBase) * mat(FresnelVertexNormalInfluence) + nvBase;
        float fresnel = saturate(powExp2(1.0 - dot(viewVec, normalize(nIrid)), power));
        fresnel = invertBy(fresnel, inverse);
        float cut = 1.0 - mat(IridescenceCutoff);
        float bandEdge = cut * 0.5 * mat(IridescenceCutoffContrast);
        float width = (1.0 - mat(IridescenceCutoffContrast)) * cut;
        float bandLo = smoothCurve(saturate(((-1.0 - bandEdge) + fresnel) / width));
        float bandHi = smoothCurve(saturate((((bandEdge - 1.0) + width) + fresnel) / width));
        float shift = ((mat(IridescenceIntensity) * mat(IridescentFresnelSlope)) * (bandHi - bandLo)) *
                      sampleMap(worldDyeMask, i.texcoord17().zw).x;

        // Albedo: the blood's colour over the map, its hue turned or the ramp over it.
        float4 albedoMap = sampleMap(albedo, i.texcoord13().xy);
        float3 bloodColor = sampleMap(tex15, matTexTransform(D4_MATTEX_BLOOD_COLOR, uvBlood)).xyz;
        float3 bloodied = lerp(albedoMap.xyz, bloodColor, m);
        float3 hsv = rgbToHsv(bloodied);
        float3 irid = hsvToRgb(float3(frac(hsv.x + shift),
                                        (min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)) - hsv.y) * shift + hsv.y, hsv.z));
        float metalMap = sampleMap(metal, i.texcoord12().zw).x;
        float3 hued = lerp(bloodied, irid, ((metalMap - 1.0) * mat(IridescentMetalFactor) + 1.0) * layer.y);
        float rampU = mat(IridescentColorGradientBoost) * shift;
        float3 ramped = lerp(bloodied, sampleMapWith(tex89, rampSampler, float2(rampU, rampU)).xyz, shift);
        float3 iridColor = mat(IridescentColorType) == IridescentColor.Ramp ? ramped : hued;

        // The dye; the roughness and metal lean to the blood's where the layer is.
        float bloodAmount = m * layer.x;
        float roughMap = sampleMap(roughness, uv0.xy).x;
        actor::Dye dye = actor::Dye(uv0.xy, sampleMap(tex54, uvDye).x, iridColor,
                          ((bloodAmount * mat(BloodRoughnessBlend)) * (mat(BloodRoughness) - roughMap)) + roughMap);

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x;
        float emMap = actor::emissiveMap(i.texcoord16().zw, gDotV);
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ? HeroEmissiveMapped.color(i.texcoord17().xy, objectPos, i)
                                                         : mat(EmissiveColor).xyz;

        // The override colour on the rim, before the vertex colour and the wetness.
        float height = actor::boundsHeight(objectPos);
        float glow = actor::rimGlow(nvn, height);
        float4 over = actor::overrideColor();
        float3 base = dye.over(iridColor);
        float3 color = lerp(base, emColor, mat(EmissiveColorLerp) * mask + emMap);
        color = lerp(color, over.xyz, over.w * glow);
        float metalBlood = ((bloodAmount * mat(BloodMetalnessBlend)) * (mat(BloodMetalness) - metalMap)) + metalMap;
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : metalBlood;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        // Frost: as the mount's, an ice tint and normal.
        float ao = sampleMap(ao, i.texcoord13().zw).x;
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0.xy));
        float3 frostNormal = frost.normal(n, objectPos);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(gDotV);

        // Dead: darker over the darkening's duration, unless held off (row 59's x).
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(dye.roughness * wet.smoothing(metalness));
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(frostNormal, tbn);
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier) + glow) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
