// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' flowing blood (`hero_opaque_bloodFlow` and its alpha test): a blood
// layer dragged along a flow map and distorted, its colour and normal over the base
// where the blood mask is; an iridescence turning the albedo's hue, or a gradient
// ramp over it; and the hero's dyes, detail normals, frost, blood and hit flash.

#include "prelude.slangh"

/// What the blood flow graphs share before their emission: the surface but for it,
/// and the emission's terms.
struct HeroBloodParts
{
    actor::Surface surface;
    float3 viewDir;
    float3 highlight;
    /// The emissive maps', the blood's dimming applied.
    float emissive;
    /// The rim glow of the mapped normal, and of the frosted one.
    float glow, glowFinal;
    /// The hit flash's emission, by its proximity.
    float flash;
};

struct HeroBloodFlowBodyUvs
{
    float vertexMask;
    [ForceInline] __init(Interpolants i) { vertexMask = i.texcoord11().z; }
};

/// The blood layer, iridescence, dyes, detail normals, frost, blood and hit flash.
struct HeroBloodFlowBody<D : IHeroDissolve, L : IHeroBloodLayout>
{
    static HeroBloodParts evaluate(Interpolants i)
    {
        HeroBloodFlowBodyUvs uv = HeroBloodFlowBodyUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 uvA = L.baseUvs(i), uvB = L.normalAoUvs(i), uvC = L.detailUvs(i), uvD = L.detailUvs2(i);
        float4 uvE = L.emissiveUvs(i);
        float vertexMask = uv.vertexMask;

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
                             mat(BloodNormalEdgeBlendThickness),
                                    mat(NormalBlendSharpness)));
        float bloodMask = saturate(toSigned(clamp(maskMap, 0.0, 1.0)));
        float4 layer = sampleMap(actor::bloodLayerMap, uvLayer);

        // Normal: the blood's map (weaker toward the silhouette, scrolled on its own UV)
        // over the scaled base map, its z lifted toward the mask's edge; laid over the
        // base where the mask is, then the detail sets'.
        float2 uvBloodNormal = L.bloodNormalUv(px.uv0, scene::time() * mat(BloodFlowScrollSpeedMain));
        float2 bloodXy = toSigned(sampleMap(actor::bloodNormalMap, actor::bloodNormalUv(uvBloodNormal, uvBlood)).xy);
        float bloodZ = normalZ(bloodXy);
        float2 baseXy = toSigned(sampleMap(normal, uvB.xy).xy);
        float baseZ = normalZ(baseXy);
        float bloodStrength = (layer.x * (1.0 - powExp2(1.0 - abs(px.gDotV), kFlowFacingPower))) *
                              mat(BloodFlowNormalIntensity);
        float baseStrength = mat(NormalIntensity);
        float3 bloodN = normalize(float3(bloodXy.x * bloodStrength + baseXy.x * baseStrength,
                                         bloodXy.y * bloodStrength + baseXy.y * baseStrength,
                                         (baseZ * baseStrength + 1.0) + (bloodZ - 1.0) * bloodStrength));
        float3 flowN = normalize(normalize(float3(bloodN.xy, bloodN.z * (edge * 2.0 + 1.0))) * length(bloodN));
        float3 baseN = lerp(float3(baseXy, baseZ), flowN, bloodMask);

        actor::DetailSets sets = actor::DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);
        float3 n = sets.laidStepwise(baseN);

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
                      sampleMap(worldDyeMask, L.iridescenceMaskUv(i)).x;

        // Albedo: the blood's colour over the map by the mask; its hue turned and its
        // saturation capped by the band (type 0), or the ramp at the band over it (type 1).
        float4 albedoMap = sampleMap(albedo, uvA.zw);
        float3 bloodColor = sampleMap(actor::bloodColorMap, matTexTransform(D4_MATTEX_BLOOD_COLOR, uvBlood)).xyz;
        float3 bloodied = lerp(albedoMap.xyz, bloodColor, bloodMask);
        float3 hsv = rgbToHsv(bloodied);
        float3 irid = hsvToRgb(float3(frac(hsv.x + shift),
                                        (min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)) - hsv.y) * shift +
                                            hsv.y, hsv.z));
        float metalMap = sampleMap(metal, uvA.xy).x;
        float3 hued = lerp(bloodied, irid, ((metalMap - 1.0) * mat(IridescentMetalFactor) + 1.0) * layer.y);
        float rampU = mat(IridescentColorGradientBoost) * shift;
        float3 ramped = lerp(bloodied, sampleMapWith(actor::colorRampMap, rampSampler, float2(rampU, rampU)).xyz,
                             shift);
        float3 iridColor = mat(IridescentColorType) == IridescentColor.Ramp ? ramped : hued;

        // The dye: a ramp coordinate from the dye texture by the material's levels,
        // the channel's ramp of three colours and its roughness offset; the roughness
        // and metal lean to the blood's where the layer is.
        float bloodAmount = bloodMask * layer.x;
        float roughMap = sampleMap(roughness, px.uv0.xy).x;
        actor::Dye dye = actor::Dye(px.uv0.xy, sets.mask, iridColor,
                                    ((bloodAmount * mat(BloodRoughnessBlend)) * (mat(BloodRoughness) - roughMap)) +
                                    roughMap);

        // Emission: the mask, the fresnel-weighted map and the colour.
        float emMask = sampleMap(emissiveMaskMap, L.emissiveMaskUv(px.uv0)).x;
        float twoSided = mat(FresnelDoubleSided);
        float emMap = actor::emissiveMap(uvE.xy, px.gDotV);
        float3 emColor = actor::emissiveColor(px.objectPos, uvE.zw, D4_MATTEX_EMISSIVE);

        float roughDetail = sets.roughness(dye.roughness);
        float chrFresnel =
            ((sampleMap(worldDyeMask, px.uv0.xy).x *
              actor::fresnel(dot(px.viewVec, unitViewNormal), twoSided, mat(FresnelPower), mat(FresnelSlope))) *
             mat(FresnelStrength)) * roughDetail;
        float3 base = dye.over(iridColor);
        float3 color = lerp(base, emColor, mat(EmissiveColorLerp) * emMask + emMap);
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);

        // Blood, then the override colour by the rim glow of the mapped normal.
        actor::Blood blood = px.blood();
        float height = actor::boundsHeight(px.objectPos);
        float glow = actor::rimGlow(unitViewNormal, height);
        float4 over = actor::overrideColor();
        color = blood.albedo(color);
        color = lerp(color, over.xyz, over.w * glow);

        actor::HitFlash hit = px.hit(viewNormal);
        color = hit.over(color);

        float metalBlood = ((bloodAmount * mat(BloodMetalnessBlend)) * (mat(BloodMetalness) - metalMap)) + metalMap;
        float metalSrc = matOn(UsesDyeOpacityPackedTexture) ? dye.tex.z : metalBlood;
        float metalness = metalSrc - metalSrc * blood.cover;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = color * wet.darkening(metalness);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        float ao = sampleMap(ao, uvB.zw).x;
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));
        float3 nFrosted = frost.normal(n, px.objectPos);
        float3 nvFrosted = mul(nFrosted, px.tbn);
        float3 highlight = actor::highlight(px.gDotV);
        float3 lit = actor::highlighted(frost.albedo(color), highlight);
        // The override again, by the rim glow of the frosted normal.
        float glowFinal = actor::rimGlow(normalize(nvFrosted), height);
        float roughWet = wet.smoothing(metalness) * blood.roughness(roughDetail);

        HeroBloodParts parts;
        parts.surface.albedo = lerp(lit, over.xyz, over.w * glowFinal);
        parts.surface.roughness = frost.roughness(roughWet);
        parts.surface.metal = frost.metal(metalness);
        parts.surface.ao = mat(AOMultiplier) * ao;
        parts.surface.viewNormal = nvFrosted;
        parts.surface.emission = 0.0;
        parts.surface.visible = fadeKept(i);
        parts.surface.alpha = D.alpha(albedoMap.w, actor::boundsAngle(px.objectPos), i);
        parts.viewDir = px.viewDir;
        parts.highlight = highlight;
        parts.emissive = ((mat(EmissiveTextureMultiplier) * (emMask + emMap)) * mat(EmissiveMultiplier)) *
                         blood.emissionScale();
        parts.glow = glow;
        parts.glowFinal = glowFinal;
        parts.flash = hit.emission();
        return parts;
    }
};

public struct HeroBloodFlow<D : IHeroDissolve> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        HeroBloodParts parts = HeroBloodFlowBody<D, HeroBloodLayoutPlain>.evaluate(i);
        actor::Surface s = parts.surface;
        s.emission = mad(lumaRec709(parts.highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (parts.emissive + parts.glow) + parts.flash) / viewExposure() +
                     parts.glowFinal;
        return s;
    }
};
