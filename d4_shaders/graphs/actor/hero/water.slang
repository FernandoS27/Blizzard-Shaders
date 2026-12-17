// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' flowing water (`hero_opaque_waterFlow` and its alpha test): the hero
// surface under a water normal, read twice (once scrolled) and refracting the maps' UVs
// where a mask allows, its albedo turned iridescent first.

#include "prelude.slangh"
struct HeroWaterFlowUvs
{
    float vertexMask;
    float2 metal, albedo, water, ao, normal, waterSecond, detail1, detail2, detail3, dyeMask, emissive;
    float2 waterMask, emissiveColor, worldDyeMask;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord10().z;
        split(i.texcoord11(), metal, albedo);
        split(i.texcoord12(), water, ao);
        normal = i.texcoord12().zw;
        split(i.texcoord13(), waterSecond, detail1);
        split(i.texcoord14(), detail2, detail3);
        split(i.texcoord15(), dyeMask, emissive);
        split(i.texcoord16(), waterMask, emissiveColor);
        worldDyeMask = i.texcoord17().xy;
    }
};

/// Metal and albedo in TEXCOORD11, the water and the normal (and AO) in 12, the water's
/// second set and the detail sets in 13 to 15, the water mask and emissive colour in 16,
/// the iridescence mask in 17.
public struct HeroWaterFlow<D : IHeroDissolve> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        HeroWaterFlowUvs uv = HeroWaterFlowUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = uv.vertexMask;

        // The water normal: its map read scrolled and still, halfway between.
        float useSecond = matOff(Normal4UVSet) ? 0.0 : 1.0;
        float2 uvWater = (uv.waterSecond - uv.water) * useSecond + uv.water;
        float2 waterXy1 =
            toSigned(sampleMap(actor::waterNormalMap,
                               float2(uvWater.x, uvWater.y + scene::time() * mat(WaterFlowSecondaryScrollSpeed))).xy);
        float waterZ1 = normalZ(waterXy1);
        float2 waterXy2 = toSigned(sampleMap(actor::waterNormalMap, uvWater).xy);
        float waterZ2 = normalZ(waterXy2);
        float2 waterXy = (waterXy1 - waterXy2) * 0.5 + waterXy2;
        float waterZ = (waterZ2 - 1.0) + (waterZ1 - waterZ2) * 0.5;

        // The refraction: the water's lean, by its mask, off grazing views.
        float4 waterMask = sampleMap(actor::waterMaskMap, uv.waterMask);
        float refraction = waterMask.x * (1.0 - powExp2(1.0 - abs(px.gDotV), kFlowFacingPower));
        float2 offset = float2((mat(WaterFlowRefractionIntensity) * waterXy.x) * refraction,
                               (mat(WaterFlowRefractionIntensity) * waterXy.y) * refraction);

        float2 baseXy = toSigned(sampleMap(normal, offset + uv.normal).xy);
        float baseZ = normalZ(baseXy);
        float3 nvBase = mul(float3(baseXy, baseZ), px.tbn);

        // The iridescence's band: a fresnel on the base normal leant toward the vertex normal.
        float inverse = asSwitch(mat(IridescentFresnelInverse));
        float power = actor::iridescentPower(mat(IridescentFresnelPower), inverse);
        float3 nIrid = (px.geomNormal - nvBase) * mat(FresnelVertexNormalInfluence) + nvBase;
        float fresnel = saturate(powExp2(1.0 - dot(px.viewVec, normalize(nIrid)), power));
        float cut = 1.0 - mat(IridescenceCutoff);
        float waterStrength = mat(WaterFlowNormalIntensity) * refraction;
        fresnel = invertBy(fresnel, inverse);
        float edge = cut * 0.5 * mat(IridescenceCutoffContrast);
        float width = (1.0 - mat(IridescenceCutoffContrast)) * cut;

        // Normal: the base map with the water's added, then each detail set's map laid over it.
        actor::DetailSets sets = actor::DetailSets(uv.dyeMask, uv.detail1, uv.detail2, uv.detail3);
        float3 watered = float3(waterStrength * waterXy.x + baseXy.x, waterStrength * waterXy.y + baseXy.y,
                                (baseZ + 1.0) + waterStrength * waterZ);
        float lo = smoothCurve(saturate(((-1.0 - edge) + fresnel) / width));
        float hi = smoothCurve(saturate((((edge - 1.0) + width) + fresnel) / width));
        float3 n =
            DetailNormal(watered).overStepwise(sets.normal1()).overStepwise(sets.normal2()).overStepwise(sets.normal3()).unit();
        float3 viewNormal = mul(n, px.tbn);

        float ao = sampleMap(ao, offset + uv.ao).x;
        float nDotV = dot(px.viewVec, normalize(viewNormal));

        // The albedo turned iridescent: its hue shifted and saturation capped by the band
        // and the mask, or a ramp laid over it.
        float3 albedoRaw = sampleMap(albedo, offset + uv.albedo).xyz;
        float metalRaw = sampleMap(metal, offset + uv.metal).x;
        float3 hsv = rgbToHsv(albedoRaw);
        float shift = ((mat(IridescenceIntensity) * mat(IridescentFresnelSlope)) * (hi - lo)) *
                      sampleMap(worldDyeMask, uv.worldDyeMask).x;
        float cappedSat = (min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)) - hsv.y) * shift + hsv.y;
        float3 irid = hsvToRgb(float3(frac(hsv.x + shift), cappedSat, hsv.z));
        float iridAmount = ((metalRaw - 1.0) * mat(IridescentMetalFactor) + 1.0) * waterMask.y;
        float rampU = mat(IridescentColorGradientBoost) * shift;
        float3 rampColor = sampleMapWith(actor::colorRampMap, rampSampler, float2(rampU, rampU)).xyz;
        float3 albedoMap = mat(IridescentColorType) == IridescentColor.Ramp ? lerp(albedoRaw, rampColor, shift)
                                                           : lerp(albedoRaw, irid, iridAmount);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));

        // The dye, over the water's roughness: the material's, by the mask, at the water.
        float roughMap = sampleMap(roughness, offset + px.uv0.xy).x;
        actor::Dye dye = actor::Dye(px.uv0.xy, sets.mask, albedoMap, (mat(WaterRoughnessBlend) * waterMask.x) *
                                    (mat(WaterRoughness) - roughMap) + roughMap);

        // Emission: the mask at the refracted UV, the fresnel-weighted map and the colour.
        float mask = sampleMap(emissiveMaskMap, offset + px.uv0.xy).x;
        float twoSided = mat(FresnelDoubleSided);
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
        float metalMap = matOn(UsesDyeOpacityPackedTexture) ? dye.tex.z : metalRaw;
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
        s.albedo = lerp(lit, over.xyz, over.w * glow);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = actor::emitted(highlight, (em.term() * blood.emissionScale() + glowBefore) + hit.emission()) +
                     glow;
        s.visible = fadeKept(i);
        s.alpha = D.alpha(sampleMap(albedo, offset + uv.albedo).w, actor::boundsAngle(px.objectPos), i);
        return s;
    }
};
