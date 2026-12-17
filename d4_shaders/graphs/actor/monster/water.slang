// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The monsters' flowing water (`monster_opaque_waterFlow`): the mount's water normal and
// iridescence without refraction, dye or frost. The iridescence turns the colour after the
// emissive lerp, the rim's override colour and the hit flash, not the albedo.

#include "prelude.slangh"

struct MonsterWaterFlowUvs
{
    float2 metal, ao, albedo, water, normal, waterSecond, emissive, emissiveColor, waterMask, worldDyeMask;
    [ForceInline] __init(Interpolants i)
    {
        split(i.texcoord12(), metal, ao);
        split(i.texcoord13(), albedo, water);
        split(i.texcoord14(), normal, waterSecond);
        split(i.texcoord15(), emissive, emissiveColor);
        split(i.texcoord16(), waterMask, worldDyeMask);
    }
};

/// Metal and AO in TEXCOORD12, albedo and the water's first set in 13, the normal and the
/// water's second set in 14, the emissive map and colour in 15, the water mask and the
/// iridescence mask in 16.
public struct MonsterWaterFlow : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterWaterFlowUvs uv = MonsterWaterFlowUvs(i);
        actor::Pixel px = actor::Pixel(i);

        float2 baseXy = toSigned(sampleMap(normal, uv.normal).xy);
        float baseZ = normalZ(baseXy);
        float3 viewNormal = mul(float3(baseXy, baseZ), px.tbn);

        float glow = px.glow(viewNormal);
        float4 overrideColor = actor::overrideColor();

        float mask = sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy).x;
        actor::Emissive em = actor::Emissive(mask, px, uv.emissive, uv.emissiveColor);

        // The iridescence's band: a fresnel on the normal leant toward the vertex normal.
        float inverse = asSwitch(mat(IridescentFresnelInverse));
        float power = actor::iridescentPower(mat(IridescentFresnelPower), inverse);
        float3 nIrid = (px.geomNormal - viewNormal) * mat(FresnelVertexNormalInfluence) + viewNormal;
        float fresnel = saturate(powExp2(1.0 - dot(px.viewVec, normalize(nIrid)), power));
        fresnel = invertBy(fresnel, inverse);
        float cut = 1.0 - mat(IridescenceCutoff);
        float edge = cut * 0.5 * mat(IridescenceCutoffContrast);
        float width = (1.0 - mat(IridescenceCutoffContrast)) * cut;
        float lo = smoothCurve(saturate(((-1.0 - edge) + fresnel) / width));
        float hi = smoothCurve(saturate((((edge - 1.0) + width) + fresnel) / width));
        float shift = ((mat(IridescenceIntensity) * mat(IridescentFresnelSlope)) * (hi - lo)) *
                      sampleMap(worldDyeMask, uv.worldDyeMask).x;

        actor::HitFlash hit = px.hit(viewNormal);
        float metalMap = sampleMap(metal, uv.metal).x;

        float3 color = em.over(sampleMap(albedo, uv.albedo).xyz);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        color = hit.over(color);

        // The colour turned iridescent: its hue shifted and saturation capped by the band and
        // the mask, or a ramp laid over it.
        float4 waterMask = sampleMap(actor::waterMaskMap, uv.waterMask);
        float3 hsv = rgbToHsv(color);
        float saturation = (min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)) - hsv.y) * shift + hsv.y;
        float3 irid = hsvToRgb(float3(frac(hsv.x + shift), saturation, hsv.z));
        float iridWeight = ((metalMap - 1.0) * mat(IridescentMetalFactor) + 1.0) * waterMask.y;
        float rampU = mat(IridescentColorGradientBoost) * shift;
        float3 rampColor = sampleMapWith(actor::colorRampMap, rampSampler, float2(rampU, rampU)).xyz;
        color = mat(IridescentColorType) == IridescentColor.Ramp ? lerp(color, rampColor, shift) :
                lerp(color, irid, iridWeight);
        color = actor::vertexColorTinted(color, i);
        float wet = actor::wetness();
        color = color * ((saturate(1.0 - metalMap * kWetPlainSpared) * -actor::kWetDarkening) * wet + 1.0);
        float3 highlight = actor::highlight(px.gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());

        // The water normal: its map read scrolled and still, halfway between, laid on the
        // normal by its mask off grazing views.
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
        float waterStrength = ((1.0 - powExp2(1.0 - abs(px.gDotV), kFlowFacingPower)) * waterMask.x) *
                              mat(WaterFlowNormalIntensity);
        float3 withWater = float3(waterStrength * waterXy.x + baseXy.x, waterStrength * waterXy.y + baseXy.y,
                                  (baseZ + 1.0) + waterStrength * waterZ);

        float roughMap = sampleMap(roughness, px.uv0.xy).x;

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = ((mat(WaterRoughnessBlend) * waterMask.x) * (mat(WaterRoughness) - roughMap) + roughMap) *
                      (wet * (metalMap * kWetPlainSmoothMetal + -kWetPlainSmoothBase) + 1.0);
        s.metal = boostedMetal(metalMap);
        s.ao = mat(AOMultiplier) * sampleMap(ao, uv.ao).x;
        s.viewNormal = mul(rsqrt(dot(withWater, withWater)) * withWater, px.tbn);
        s.emission = actor::emitted(highlight, (hit.emission() + glow) + em.term());
        s.visible = fadeKept(i);
        s.alpha = 1.0;
        return s;
    }
};
