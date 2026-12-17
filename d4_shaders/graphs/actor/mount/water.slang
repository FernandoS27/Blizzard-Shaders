// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' flowing water (`mount_opaque_waterFlow` and its alpha test): the item's water
// normal, refraction and iridescence under the mount's glass-like tail (dye, rim glow and
// override colour, frost, death), without detail maps.

#include "prelude.slangh"

struct MountWaterFlowUvs
{
    float vertexMask;
    float2 metal, albedo, water, ao, normal, waterSecond, dyeMask, emissive, emissiveColor, waterMask;
    float2 worldDyeMask;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord10().z;
        split(i.texcoord11(), metal, albedo);
        split(i.texcoord12(), water, ao);
        normal = i.texcoord12().zw;
        split(i.texcoord13(), waterSecond, dyeMask);
        split(i.texcoord14(), emissive, emissiveColor);
        split(i.texcoord15(), waterMask, worldDyeMask);
    }
};

/// The water on TEXCOORD12's xy (or 13's), the normal and AO on 12's zw, metal and albedo
/// in 11, the dye mask on 13's zw, the emissive map and colour in 14, the water mask and
/// the iridescence mask in 15, the frost's vertex mask on 10's z.
public struct MountWaterFlow : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MountWaterFlowUvs uv = MountWaterFlowUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = uv.vertexMask;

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

        float2 baseXy = toSigned(sampleMap(normal, offset + uv.normal).xy);
        float baseZ = normalZ(baseXy);
        float3 nvBase = mul(float3(baseXy, baseZ), px.tbn);
        float3 withWater = float3(waterStrength * waterXy.x + baseXy.x, waterStrength * waterXy.y + baseXy.y,
                                  (baseZ + 1.0) + waterStrength * waterZ);
        float3 n = rsqrt(dot(withWater, withWater)) * withWater;
        float3 nvUnit = normalize(mul(n, px.tbn));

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

        float4 albedoRaw = sampleMap(albedo, offset + uv.albedo);
        float ao = sampleMap(ao, offset + uv.ao).x;
        float metalRaw = sampleMap(metal, offset + uv.metal).x;

        // The dye: as the hero's.

        // The albedo turned iridescent: its hue shifted and saturation capped by the band
        // and the mask, or a ramp laid over it.
        float3 hsv = rgbToHsv(albedoRaw.xyz);
        float saturation = (min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)) - hsv.y) * shift + hsv.y;
        float3 irid = hsvToRgb(float3(frac(hsv.x + shift), saturation, hsv.z));
        float iridWeight = ((metalRaw - 1.0) * mat(IridescentMetalFactor) + 1.0) * waterMask.y;
        float rampU = mat(IridescentColorGradientBoost) * shift;
        float3 rampColor = sampleMapWith(actor::colorRampMap, rampSampler, float2(rampU, rampU)).xyz;
        float3 albedoMap = mat(IridescentColorType) == IridescentColor.Ramp ? lerp(albedoRaw.xyz, rampColor, shift)
                                                           : lerp(albedoRaw.xyz, irid, iridWeight);

        // The roughness, leant to the water's by the mask.
        float roughMap = sampleMap(roughness, offset + px.uv0.xy).x;
        actor::Dye dye = actor::Dye(px.uv0.xy, sampleMap(dyeMaskMap, uv.dyeMask).x, albedoMap,
                                    (mat(WaterRoughnessBlend) * waterMask.x) * (mat(WaterRoughness) - roughMap) +
                                    roughMap);
        float metalness = matOn(UsesDyeOpacityPackedTexture) ? dye.tex.z : metalRaw;

        // Emission: the mask at the refracted UV, the fresnel-weighted map and the colour.
        float mask = sampleMap(emissiveMaskMap, offset + px.uv0.xy).x;
        float emMap = actor::emissiveMap(uv.emissive, px.gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ?
                         HeroEmissiveMapped.color(uv.emissiveColor, px.objectPos, i) : mat(EmissiveColor).xyz;
        float glow = actor::rimGlow(nvUnit, actor::boundsHeight(px.objectPos));
        float4 overrideColor = actor::overrideColor();

        float3 base = dye.over(albedoMap);
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        // Frost: as the glass's; its ice normal laid over the water's.
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));
        float2 ice = actor::iceTexel(px.objectPos);
        float2 iceN = toSigned(ice);
        // Unlike the glass, the ice's offsets are taken from the water normal first.
        float3 toIce = float3((-kIceNormalHalf - n.x) + ice.x * kIceNormalSpread, (-kIceNormalHalf - n.y) + ice.y *
                              kIceNormalSpread,
                              (1.0 - n.z) + (normalZ(iceN) - 1.0) * kIceNormalDepth);
        float3 nFrost = toIce * frost.cover + n;
        color = frost.albedo(color);
        float3 highlight = actor::highlight(px.gDotV);

        // Dead: darker over the darkening's duration, unless held off (row 59's x).
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(wet.smoothing(metalness) * dye.roughness);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrost, px.tbn);
        s.emission = actor::emitted(highlight, HeroEmissiveMapped.term(mask, emMap, float2(0.0, 0.0)) + glow);
        s.visible = fadeKept(i);
        s.alpha = albedoRaw.w;
        return s;
    }
};
