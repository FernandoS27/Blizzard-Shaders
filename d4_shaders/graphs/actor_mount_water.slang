// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' flowing water (`mount_opaque_waterFlow` and its alpha test): the item's water
// normal, refraction and iridescence under the mount's glass-like tail (dye, rim glow and
// override colour, frost, death), without detail maps.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The water on TEXCOORD12's xy (or 13's), the normal and AO on 12's zw, metal and albedo
/// in 11, the dye mask on 13's zw, the emissive map and colour in 14, the water mask and
/// the iridescence mask in 15, the frost's vertex mask on 10's z.
public struct MountWaterFlow : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float4 tc11 = i.texcoord11(), tc12 = i.texcoord12();
        float vertexMask = i.texcoord10().z;

        // The water normal: its map read scrolled and still, halfway between.
        float uvSwitch = mat(Normal4UVSet) < 0.5 ? 0.0 : 1.0;
        float2 uvWater = (i.texcoord13().xy - tc12.xy) * uvSwitch + tc12.xy;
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
        float4 waterMask = sampleMap(tex107, i.texcoord15().xy);
        float refraction = waterMask.x * (1.0 - powExp2(1.0 - abs(gDotV), 3.0));
        float2 offset = float2((mat(WaterFlowRefractionIntensity) * waterXy.x) * refraction,
                               (mat(WaterFlowRefractionIntensity) * waterXy.y) * refraction);
        float waterStrength = mat(WaterFlowNormalIntensity) * refraction;

        float2 baseXy = sampleMap(normal, offset + tc12.zw).xy * 2.0 - 1.0;
        float baseZ = normalZ(baseXy);
        float3x3 tbn = i.tangentFrame();
        float3 nvBase = mul(float3(baseXy, baseZ), tbn);
        float3 withWater = float3(waterStrength * waterXy.x + baseXy.x, waterStrength * waterXy.y + baseXy.y,
                                  (baseZ + 1.0) + waterStrength * waterZ);
        float3 n = rsqrt(dot(withWater, withWater)) * withWater;
        float3 nvUnit = normalize(mul(n, tbn));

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
                      sampleMap(worldDyeMask, i.texcoord15().zw).x;

        float4 albedoRaw = sampleMap(albedo, offset + tc11.zw);
        float ao = sampleMap(ao, offset + tc12.zw).x;
        float metalRaw = sampleMap(metal, offset + tc11.xy).x;

        // The dye: as the hero's.

        // The albedo turned iridescent: its hue shifted and saturation capped by the band
        // and the mask, or a ramp laid over it.
        float3 hsv = rgbToHsv(albedoRaw.xyz);
        float saturation = (min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)) - hsv.y) * shift + hsv.y;
        float3 irid = hsvToRgb(float3(frac(hsv.x + shift), saturation, hsv.z));
        float iridWeight = ((metalRaw - 1.0) * mat(IridescentMetalFactor) + 1.0) * waterMask.y;
        float rampU = mat(IridescentColorGradientBoost) * shift;
        float3 rampColor = sampleMapWith(tex89, rampSampler, float2(rampU, rampU)).xyz;
        float3 albedoMap = mat(IridescentColorType) == IridescentColor.Ramp ? lerp(albedoRaw.xyz, rampColor, shift)
                                                           : lerp(albedoRaw.xyz, irid, iridWeight);

        // The roughness, leant to the water's by the mask.
        float roughMap = sampleMap(roughness, offset + uv0).x;
        actor::Dye dye = actor::Dye(uv0, sampleMap(tex54, i.texcoord13().zw).x, albedoMap,
                          (mat(WaterRoughnessBlend) * waterMask.x) * (mat(WaterRoughness) - roughMap) + roughMap);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : metalRaw;

        // Emission: the mask at the refracted UV, the fresnel-weighted map and the colour.
        float mask = sampleMap(tex86, offset + uv0).x;
        float emMap = actor::emissiveMap(i.texcoord14().xy, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ? HeroEmissiveMapped.color(i.texcoord14().zw, objectPos, i)
                                                         : mat(EmissiveColor).xyz;
        float glow = actor::rimGlow(nvUnit, actor::boundsHeight(objectPos));
        float4 overrideColor = actor::overrideColor();

        float3 base = dye.over(albedoMap);
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        // Frost: as the glass's; its ice normal laid over the water's.
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0));
        float2 ice = actor::iceTexel(objectPos);
        float2 iceN = ice * 2.0 - 1.0;
        // Unlike the glass, the ice's offsets are taken from the water normal first.
        float3 toIce = float3((-0.200000003 - n.x) + ice.x * 0.400000006, (-0.200000003 - n.y) + ice.y * 0.400000006,
                              (1.0 - n.z) + (normalZ(iceN) - 1.0) * 0.200000003);
        float3 nFrost = toIce * frost.cover + n;
        color = frost.albedo(color);
        float3 highlight = actor::highlight(gDotV);

        // Dead: darker over the darkening's duration, unless held off (row 59's x).
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(wet.smoothing(metalness) * dye.roughness);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrost, tbn);
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         HeroEmissiveMapped.term(mask, emMap, float4(0.0, 0.0, 0.0, 0.0)) + glow) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = albedoRaw.w;
        return s;
    }
};
