// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The items' flowing water (`item_opaque_waterFlow` and its alpha test): the item
// surface under the hero's water normal, which refracts the maps' UVs where its mask
// allows; the albedo turned iridescent, the roughness leant to the water's.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The water on TEXCOORD10's xy (or 11's), metal and albedo in 9, the normal and AO on
/// 10's zw, the detail sets on 11's zw and 12, the dye mask and the emissive map in 13,
/// the water mask and the emissive colour in 14, the iridescence mask on 15's xy.
public struct ItemWaterFlow : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7();
        float4 tc9 = i.texcoord9(), tc10 = i.texcoord10();

        // The water normal: its map read scrolled and still, halfway between.
        float uvSwitch = mat(Normal4UVSet) < 0.5 ? 0.0 : 1.0;
        float2 uvWater = (i.texcoord11().xy - tc10.xy) * uvSwitch + tc10.xy;
        float2 scrolledXy =
            sampleMap(tex50, float2(uvWater.x, uvWater.y + scene::time() * mat(WaterFlowSecondaryScrollSpeed))).xy * 2.0 - 1.0;
        float scrolledZ = normalZ(scrolledXy);
        float2 stillXy = sampleMap(tex50, uvWater).xy * 2.0 - 1.0;
        float stillZ = normalZ(stillXy);
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float2 waterXy = (scrolledXy - stillXy) * 0.5 + stillXy;
        float waterZ = (stillZ - 1.0) + (scrolledZ - stillZ) * 0.5;
        float gDotV = dot(viewVec, normalize(geomNormal));

        // The refraction: the water's lean, by its mask, off grazing views.
        float4 waterMask = sampleMap(tex107, i.texcoord14().xy);
        float refraction = waterMask.x * (1.0 - powExp2(1.0 - abs(gDotV), 3.0));
        float2 offset = float2((mat(WaterFlowRefractionIntensity) * waterXy.x) * refraction,
                               (mat(WaterFlowRefractionIntensity) * waterXy.y) * refraction);
        float waterStrength = mat(WaterFlowNormalIntensity) * refraction;

        actor::DetailSets sets = actor::DetailSets(i.texcoord13().xy, i.texcoord11().zw, i.texcoord12().xy, i.texcoord12().zw);

        // Normal: the base map with the water's added, then each detail set's map laid
        // over it as the item lays them.
        float2 baseXy = sampleMap(normal, offset + tc10.zw).xy * 2.0 - 1.0;
        float baseZ = normalZ(baseXy);
        float3 withWater = float3(baseXy.x + waterStrength * waterXy.x, baseXy.y + waterStrength * waterXy.y,
                                  (waterStrength * waterZ + 1.0) + baseZ);
        float3 n = DetailNormal(withWater).overStepwise(sets.normal1()).over(sets.normal2()).over(sets.normal3()).unit();

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);
        float3 nvBase = mul(float3(baseXy, baseZ), tbn);

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // The iridescence's band: a fresnel on the base normal leant toward the vertex normal.
        float inverse = asSwitch(mat(IridescentFresnelInverse));
        float power = actor::iridescentPower(mat(IridescentFresnelPower), inverse);
        float3 nIrid = (geomNormal - nvBase) * mat(FresnelVertexNormalInfluence) + nvBase;
        float fresnel = saturate(powExp2(1.0 - dot(viewVec, normalize(nIrid)), power));
        fresnel = invertBy(fresnel, inverse);
        float cut = 1.0 - mat(IridescenceCutoff);
        float edge = cut * 0.5 * mat(IridescenceCutoffContrast);
        float width = (1.0 - mat(IridescenceCutoffContrast)) * cut;
        float lo = smoothCurve(saturate(((-1.0 - edge) + fresnel) / width));
        float hi = smoothCurve(saturate((((edge - 1.0) + width) + fresnel) / width));
        float shift = ((mat(IridescenceIntensity) * mat(IridescentFresnelSlope)) * (hi - lo)) *
                      sampleMap(worldDyeMask, i.texcoord15().xy).x;

        // The albedo turned iridescent: its hue shifted and saturation capped by the band
        // and the mask, or a ramp laid over it.
        float4 albedoRaw = sampleMap(albedo, offset + tc9.zw);
        float metalRaw = sampleMap(metal, offset + tc9.xy).x;
        float3 hsv = rgbToHsv(albedoRaw.xyz);
        float saturation = (min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)) - hsv.y) * shift + hsv.y;
        float3 irid = hsvToRgb(float3(frac(hsv.x + shift), saturation, hsv.z));
        float iridWeight = ((metalRaw - 1.0) * mat(IridescentMetalFactor) + 1.0) * waterMask.y;
        float rampU = mat(IridescentColorGradientBoost) * shift;
        float3 rampColor = sampleMapWith(tex89, rampSampler, float2(rampU, rampU)).xyz;
        float3 albedoMap = mat(IridescentColorType) == IridescentColor.Ramp ? lerp(albedoRaw.xyz, rampColor, shift)
                                                           : lerp(albedoRaw.xyz, irid, iridWeight);

        // Emission: the mask at the refracted UV, the fresnel-weighted map and the colour.
        float2 uv0 = i.texcoord8().xy;
        float mask = sampleMap(tex86, offset + uv0).x;
        float emMap = actor::emissiveMap(i.texcoord13().zw, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(objectPos, i.texcoord14().zw, D4_MATTEX_EMISSIVE);

        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        float4 hitFlash = actor::hitFlash();
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float highlightFresnel = powExp2(1.0 - gDotV, hitFlash.y);
        float metalness = metalRaw - metalRaw * blood.cover;
        float3 unitViewNormal = normalize(viewNormal);
        float glow = actor::rimGlow(unitViewNormal, actor::boundsHeight(objectPos));
        float4 overrideColor = actor::overrideColor();

        // Albedo: toward the emissive colour, then blood, the override colour on the rim,
        // the hit flash's tint and colour, and the highlight.
        float3 color = lerp(albedoMap, emColor, emLerp);
        color = blood.albedo(color);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float emission = actor::itemEmission(mask + emMap, blood, glow, hit, highlightFresnel);
        float3 lit = hit.over(color) +
                     (actor::highlightColor() * highlightFresnel) * actor::highlightAlbedoWeight();

        // A hostile player's item: red toward the rim and with its glow.
        float rim = 1.0 - abs(gDotV);
        float rimSq = rim * rim;
        float pvp = saturate(rimSq + emission * mat(PvPEmissiveTintFactor)) * actor::pvpTint();

        // The roughness, its detail sets' and the water's by the mask.
        float roughMap = sampleMap(roughness, offset + uv0).x;
        float roughDetail =
            saturate((sets.roughnessOffset() + roughMap) +
                     (mat(WaterRoughnessBlend) * waterMask.x) * (mat(WaterRoughness) - roughMap));
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Item);

        actor::Surface s;
        s.metal = boostedMetal(metalness);
        s.albedo = actor::pvpTinted(lit, pvp);
        s.roughness = blood.roughness(roughDetail) * wet.smoothing(metalness);
        s.ao = sampleMap(ao, offset + tc10.zw).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = mat(PvPGlowIntensity) * rimSq * actor::pvpTint() + emission;
        s.visible = fadeKept(i);
        s.alpha = albedoRaw.w;
        return s;
    }
};
