// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The items' flowing water (`item_opaque_waterFlow` and its alpha test): the item
// surface under the hero's water normal, which refracts the maps' UVs where its mask
// allows; the albedo turned iridescent, the roughness leant to the water's.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The water on TEXCOORD10's xy (or 11's), metal and albedo in 9, the normal and AO on
/// 10's zw, the detail sets on 11's zw and 12, the dye mask and the emissive map in 13,
/// the water mask and the emissive colour in 14, the iridescence mask on 15's xy.
public struct ItemWaterFlow : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7();
        float4 tc9 = i.texcoord9(), tc10 = i.texcoord10();

        // The water normal: its map read scrolled and still, halfway between.
        float uvSwitch = mat(Normal4UVSet) < 0.5 ? 0.0 : 1.0;
        float2 uvWater = (i.texcoord11().xy - tc10.xy) * uvSwitch + tc10.xy;
        float2 scrolledXy =
            d4Sample(tex50, float2(uvWater.x, uvWater.y + d4Time() * mat(WaterFlowSecondaryScrollSpeed))).xy * 2.0 - 1.0;
        float scrolledZ = d4NormalZ(scrolledXy);
        float2 stillXy = d4Sample(tex50, uvWater).xy * 2.0 - 1.0;
        float stillZ = d4NormalZ(stillXy);
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float2 waterXy = (scrolledXy - stillXy) * 0.5 + stillXy;
        float waterZ = (stillZ - 1.0) + (scrolledZ - stillZ) * 0.5;
        float gDotV = dot(v, normalize(g));

        // The refraction: the water's lean, by its mask, off grazing views.
        float4 waterMask = d4Sample(tex107, i.texcoord14().xy);
        float refraction = waterMask.x * (1.0 - d4Pow(1.0 - abs(gDotV), 3.0));
        float2 offset = float2((mat(WaterFlowRefractionIntensity) * waterXy.x) * refraction,
                               (mat(WaterFlowRefractionIntensity) * waterXy.y) * refraction);
        float waterStrength = mat(WaterFlowNormalIntensity) * refraction;

        D4DetailSets sets = D4DetailSets(i.texcoord13().xy, i.texcoord11().zw, i.texcoord12().xy, i.texcoord12().zw);

        // Normal: the base map with the water's added, then each detail set's map laid
        // over it as the item lays them.
        float2 baseXy = d4Sample(normal, offset + tc10.zw).xy * 2.0 - 1.0;
        float baseZ = d4NormalZ(baseXy);
        float3 withWater = float3(baseXy.x + waterStrength * waterXy.x, baseXy.y + waterStrength * waterXy.y,
                                  (waterStrength * waterZ + 1.0) + baseZ);
        float3 n = D4DetailNormal(withWater).overStepwise(sets.normal1()).over(sets.normal2()).over(sets.normal3()).unit();

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);
        float3 nvBase = mul(float3(baseXy, baseZ), tbn);

        float flash = d4HitFlashFresnel(nv, g, vd);

        // The iridescence's band: a fresnel on the base normal leant toward the vertex normal.
        float inverse = d4Switch(mat(IridescentFresnelInverse));
        float power = d4IridescentPower(mat(IridescentFresnelPower), inverse);
        float3 nIrid = (g - nvBase) * mat(FresnelVertexNormalInfluence) + nvBase;
        float fresnel = saturate(d4Pow(1.0 - dot(v, normalize(nIrid)), power));
        fresnel = d4InvertBy(fresnel, inverse);
        float cut = 1.0 - mat(IridescenceCutoff);
        float edge = cut * 0.5 * mat(IridescenceCutoffContrast);
        float width = (1.0 - mat(IridescenceCutoffContrast)) * cut;
        float lo = d4SmoothCurve(saturate(((-1.0 - edge) + fresnel) / width));
        float hi = d4SmoothCurve(saturate((((edge - 1.0) + width) + fresnel) / width));
        float shift = ((mat(IridescenceIntensity) * mat(IridescentFresnelSlope)) * (hi - lo)) *
                      d4Sample(worldDyeMask, i.texcoord15().xy).x;

        // The albedo turned iridescent: its hue shifted and saturation capped by the band
        // and the mask, or a ramp laid over it.
        float4 albedoRaw = d4Sample(albedo, offset + tc9.zw);
        float metalRaw = d4Sample(metal, offset + tc9.xy).x;
        float3 hsv = d4RgbToHsv(albedoRaw.xyz);
        float saturation = (min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)) - hsv.y) * shift + hsv.y;
        float3 irid = d4HsvToRgb(float3(frac(hsv.x + shift), saturation, hsv.z));
        float iridWeight = ((metalRaw - 1.0) * mat(IridescentMetalFactor) + 1.0) * waterMask.y;
        float rampU = mat(IridescentColorGradientBoost) * shift;
        float3 rampColor = d4SampleWith(tex89, rampSampler, float2(rampU, rampU)).xyz;
        float3 albedoMap = mat(IridescentColorType) == 1.0 ? lerp(albedoRaw.xyz, rampColor, shift)
                                                           : lerp(albedoRaw.xyz, irid, iridWeight);

        // Emission: the mask at the refracted UV, the fresnel-weighted map and the colour.
        float2 uv0 = i.texcoord8().xy;
        float mask = d4Sample(tex86, offset + uv0).x;
        float emMap = d4ActorEmissiveMap(i.texcoord13().zw, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, i.texcoord14().zw, D4_MATTEX_EMISSIVE);

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float4 hitFlash = d4HitFlash();
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float highlightFresnel = d4Pow(1.0 - gDotV, hitFlash.y);
        float metalness = metalRaw - metalRaw * blood;
        float3 nvUnit = normalize(nv);
        float glow = d4ActorRimGlow(nvUnit, d4BoundsHeight(obj));
        float4 overrideColor = d4ActorOverrideColor();

        // Albedo: toward the emissive colour, then blood, the override colour on the rim,
        // the hit flash's tint and colour, and the highlight.
        float3 color = lerp(albedoMap, emColor, emLerp);
        color = lerp(color, mat(BloodColor).xyz, blood);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float emission = d4ItemEmission(mask + emMap, blood, glow, hit, highlightFresnel);
        float3 lit = hit.over(color) +
                     (d4HighlightColor() * highlightFresnel) * d4HighlightAlbedoWeight();

        // A hostile player's item: red toward the rim and with its glow.
        float rim = 1.0 - abs(gDotV);
        float rimSq = rim * rim;
        float pvp = saturate(rimSq + emission * mat(PvPEmissiveTintFactor)) * d4PvpTint();

        // The roughness, its detail sets' and the water's by the mask.
        float roughMap = d4Sample(roughness, offset + uv0).x;
        float roughDetail =
            saturate((sets.roughnessOffset() + roughMap) +
                     (mat(WaterRoughnessBlend) * waterMask.x) * (mat(WaterRoughness) - roughMap));
        float wet = d4ActorWetness();

        D4ActorSurface s;
        s.metal = d4BoostedMetal(metalness);
        s.albedo = d4PvpTinted(lit, pvp);
        s.roughness = d4BloodiedRoughness(roughDetail, blood) * d4WetRoughnessItem(metalness, wet);
        s.ao = d4Sample(ao, offset + tc10.zw).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = mat(PvPGlowIntensity) * rimSq * d4PvpTint() + emission;
        s.visible = d4FadeKept(i);
        s.alpha = albedoRaw.w;
        return s;
    }
};
