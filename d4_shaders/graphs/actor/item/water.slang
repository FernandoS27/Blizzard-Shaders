// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The items' flowing water (`item_opaque_waterFlow` and its alpha test): the item
// surface under the hero's water normal, which refracts the maps' UVs where its mask
// allows; the albedo turned iridescent, the roughness leant to the water's.

#include "prelude.slangh"
struct ItemWaterFlowUvs
{
    float2 metal, albedo, water, ao, normal, waterSecond, detail1, detail2, detail3, dyeMask, emissive;
    float2 waterMask, emissiveColor, worldDyeMask;
    [ForceInline] __init(Interpolants i)
    {
        split(i.texcoord9(), metal, albedo);
        split(i.texcoord10(), water, ao);
        normal = i.texcoord10().zw;
        split(i.texcoord11(), waterSecond, detail1);
        split(i.texcoord12(), detail2, detail3);
        split(i.texcoord13(), dyeMask, emissive);
        split(i.texcoord14(), waterMask, emissiveColor);
        worldDyeMask = i.texcoord15().xy;
    }
};

/// The water on TEXCOORD10's xy (or 11's), metal and albedo in 9, the normal and AO on
/// 10's zw, the detail sets on 11's zw and 12, the dye mask and the emissive map in 13,
/// the water mask and the emissive colour in 14, the iridescence mask on 15's xy.
public struct ItemWaterFlow : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        ItemWaterFlowUvs uv = ItemWaterFlowUvs(i);
        actor::Pixel px = actor::Pixel(i);

        // The water normal: its map read scrolled and still, halfway between.
        float uvSwitch = matOff(Normal4UVSet) ? 0.0 : 1.0;
        float2 uvWater = (uv.waterSecond - uv.water) * uvSwitch + uv.water;
        float2 scrolledXy =
            toSigned(sampleMap(actor::waterNormalMap,
                               float2(uvWater.x, uvWater.y + scene::time() * mat(WaterFlowSecondaryScrollSpeed))).xy);
        float scrolledZ = normalZ(scrolledXy);
        float2 stillXy = toSigned(sampleMap(actor::waterNormalMap, uvWater).xy);
        float stillZ = normalZ(stillXy);
        float2 waterXy = (scrolledXy - stillXy) * 0.5 + stillXy;
        float waterZ = (stillZ - 1.0) + (scrolledZ - stillZ) * 0.5;

        // The refraction: the water's lean, by its mask, off grazing views.
        float4 waterMask = sampleMap(actor::waterMaskMap, uv.waterMask);
        float refraction = waterMask.x * (1.0 - powExp2(1.0 - abs(px.gDotV), kFlowFacingPower));
        float2 offset = float2((mat(WaterFlowRefractionIntensity) * waterXy.x) * refraction,
                               (mat(WaterFlowRefractionIntensity) * waterXy.y) * refraction);
        float waterStrength = mat(WaterFlowNormalIntensity) * refraction;

        actor::DetailSets sets = actor::DetailSets(uv.dyeMask, uv.detail1, uv.detail2,
                                                   uv.detail3);

        // Normal: the base map with the water's added, then each detail set's map laid
        // over it as the item lays them.
        float2 baseXy = toSigned(sampleMap(normal, offset + uv.normal).xy);
        float baseZ = normalZ(baseXy);
        float3 withWater = float3(baseXy.x + waterStrength * waterXy.x, baseXy.y + waterStrength * waterXy.y,
                                  (waterStrength * waterZ + 1.0) + baseZ);
        float3 n =
            DetailNormal(withWater).overStepwise(sets.normal1()).over(sets.normal2()).over(sets.normal3()).unit();

        float3 viewNormal = mul(n, px.tbn);
        float3 nvBase = mul(float3(baseXy, baseZ), px.tbn);

        // The iridescence's band: a fresnel on the base normal leant toward the vertex normal.
        float inverse = asSwitch(mat(IridescentFresnelInverse));
        float power = actor::iridescentPower(mat(IridescentFresnelPower), inverse);
        float3 nIrid = (px.geomNormal - nvBase) * mat(FresnelVertexNormalInfluence) + nvBase;
        float fresnel = saturate(powExp2(1.0 - dot(px.viewVec, normalize(nIrid)), power));
        fresnel = invertBy(fresnel, inverse);
        float cut = 1.0 - mat(IridescenceCutoff);
        float edge = cut * 0.5 * mat(IridescenceCutoffContrast);
        float width = (1.0 - mat(IridescenceCutoffContrast)) * cut;
        float lo = smoothCurve(saturate(((-1.0 - edge) + fresnel) / width));
        float hi = smoothCurve(saturate((((edge - 1.0) + width) + fresnel) / width));
        float shift = ((mat(IridescenceIntensity) * mat(IridescentFresnelSlope)) * (hi - lo)) *
                      sampleMap(worldDyeMask, uv.worldDyeMask).x;

        // The albedo turned iridescent: its hue shifted and saturation capped by the band
        // and the mask, or a ramp laid over it.
        float4 albedoRaw = sampleMap(albedo, offset + uv.albedo);
        float metalRaw = sampleMap(metal, offset + uv.metal).x;
        float3 hsv = rgbToHsv(albedoRaw.xyz);
        float saturation = (min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)) - hsv.y) * shift + hsv.y;
        float3 irid = hsvToRgb(float3(frac(hsv.x + shift), saturation, hsv.z));
        float iridWeight = ((metalRaw - 1.0) * mat(IridescentMetalFactor) + 1.0) * waterMask.y;
        float rampU = mat(IridescentColorGradientBoost) * shift;
        float3 rampColor = sampleMapWith(actor::colorRampMap, rampSampler, float2(rampU, rampU)).xyz;
        float3 albedoMap = mat(IridescentColorType) == IridescentColor.Ramp ? lerp(albedoRaw.xyz, rampColor, shift)
                                                           : lerp(albedoRaw.xyz, irid, iridWeight);

        // Emission: the mask at the refracted UV, the fresnel-weighted map and the colour.
        float mask = sampleMap(emissiveMaskMap, offset + px.uv0.xy).x;
        actor::Emissive em = actor::Emissive(mask, px, uv.emissive, uv.emissiveColor);

        actor::Blood blood = px.blood();
        float4 hitFlash = actor::hitFlash();
        actor::HitFlash hit = px.hit(viewNormal);
        float highlightFresnel = powExp2(1.0 - px.gDotV, hitFlash.y);
        float metalness = metalRaw - metalRaw * blood.cover;
        float3 unitViewNormal = normalize(viewNormal);
        float glow = actor::rimGlow(unitViewNormal, actor::boundsHeight(px.objectPos));
        float4 overrideColor = actor::overrideColor();

        // Albedo: toward the emissive colour, then blood, the override colour on the rim,
        // the hit flash's tint and colour, and the highlight.
        float3 color = em.over(albedoMap);
        color = blood.albedo(color);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float emission = actor::itemEmission(mask + em.map, blood, glow, hit, highlightFresnel);
        float3 lit = hit.over(color) +
                     (actor::highlightColor() * highlightFresnel) * actor::highlightAlbedoWeight();

        // A hostile player's item: red toward the rim and with its glow.
        float rim = 1.0 - abs(px.gDotV);
        float rimSq = rim * rim;
        float pvp = saturate(rimSq + emission * mat(PvPEmissiveTintFactor)) * actor::pvpTint();

        // The roughness, its detail sets' and the water's by the mask.
        float roughMap = sampleMap(roughness, offset + px.uv0.xy).x;
        float roughDetail =
            saturate((sets.roughnessOffset() + roughMap) +
                     (mat(WaterRoughnessBlend) * waterMask.x) * (mat(WaterRoughness) - roughMap));
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Item);

        actor::Surface s;
        s.metal = boostedMetal(metalness);
        s.albedo = actor::pvpTinted(lit, pvp);
        s.roughness = blood.roughness(roughDetail) * wet.smoothing(metalness);
        s.ao = sampleMap(ao, offset + uv.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = mat(PvPGlowIntensity) * rimSq * actor::pvpTint() + emission;
        s.visible = fadeKept(i);
        s.alpha = albedoRaw.w;
        return s;
    }
};
