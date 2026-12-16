// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The monsters' flowing water (`monster_opaque_waterFlow`): the mount's water normal and
// iridescence without refraction, dye or frost. The iridescence turns the colour after the
// emissive lerp, the rim's override colour and the hit flash, not the albedo.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and AO in TEXCOORD12, albedo and the water's first set in 13, the normal and the
/// water's second set in 14, the emissive map and colour in 15, the water mask and the
/// iridescence mask in 16.
public struct MonsterWaterFlow : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 tc13 = i.texcoord13(), tc14 = i.texcoord14(), tc15 = i.texcoord15(), tc16 = i.texcoord16();

        float2 baseXy = sampleMap(normal, tc14.xy).xy * 2.0 - 1.0;
        float baseZ = normalZ(baseXy);
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);
        float glow = actor::rimGlow(normalize(viewNormal), actor::boundsHeight(objectPos));
        float4 overrideColor = actor::overrideColor();

        float mask = sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x;
        float emMap = actor::emissiveMap(tc15.xy, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(objectPos, tc15.zw, D4_MATTEX_EMISSIVE);

        // The iridescence's band: a fresnel on the normal leant toward the vertex normal.
        float inverse = asSwitch(mat(IridescentFresnelInverse));
        float power = actor::iridescentPower(mat(IridescentFresnelPower), inverse);
        float3 nIrid = (geomNormal - viewNormal) * mat(FresnelVertexNormalInfluence) + viewNormal;
        float fresnel = saturate(powExp2(1.0 - dot(viewVec, normalize(nIrid)), power));
        fresnel = invertBy(fresnel, inverse);
        float cut = 1.0 - mat(IridescenceCutoff);
        float edge = cut * 0.5 * mat(IridescenceCutoffContrast);
        float width = (1.0 - mat(IridescenceCutoffContrast)) * cut;
        float lo = smoothCurve(saturate(((-1.0 - edge) + fresnel) / width));
        float hi = smoothCurve(saturate((((edge - 1.0) + width) + fresnel) / width));
        float shift = ((mat(IridescenceIntensity) * mat(IridescentFresnelSlope)) * (hi - lo)) * sampleMap(worldDyeMask, tc16.zw).x;

        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float metalMap = sampleMap(metal, i.texcoord12().xy).x;

        float3 color = lerp(sampleMap(albedo, tc13.xy).xyz, emColor, emLerp);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        color = hit.over(color);

        // The colour turned iridescent: its hue shifted and saturation capped by the band and
        // the mask, or a ramp laid over it.
        float4 waterMask = sampleMap(tex107, tc16.xy);
        float3 hsv = rgbToHsv(color);
        float saturation = (min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)) - hsv.y) * shift + hsv.y;
        float3 irid = hsvToRgb(float3(frac(hsv.x + shift), saturation, hsv.z));
        float iridWeight = ((metalMap - 1.0) * mat(IridescentMetalFactor) + 1.0) * waterMask.y;
        float rampU = mat(IridescentColorGradientBoost) * shift;
        float3 rampColor = sampleMapWith(tex89, rampSampler, float2(rampU, rampU)).xyz;
        color = mat(IridescentColorType) == IridescentColor.Ramp ? lerp(color, rampColor, shift) : lerp(color, irid, iridWeight);
        color = actor::vertexColorTinted(color, i);
        float wet = actor::wetness();
        color = color * ((saturate(1.0 - metalMap * 0.300000012) * -0.649999976) * wet + 1.0);
        float3 highlight = actor::highlight(gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());

        // The water normal: its map read scrolled and still, halfway between, laid on the
        // normal by its mask off grazing views.
        float uvSwitch = mat(Normal4UVSet) < 0.5 ? 0.0 : 1.0;
        float2 uvWater = (tc14.zw - tc13.zw) * uvSwitch + tc13.zw;
        float2 scrolledXy =
            sampleMap(tex50, float2(uvWater.x, uvWater.y + scene::time() * mat(WaterFlowSecondaryScrollSpeed))).xy * 2.0 - 1.0;
        float scrolledZ = normalZ(scrolledXy);
        float2 stillXy = sampleMap(tex50, uvWater).xy * 2.0 - 1.0;
        float stillZ = normalZ(stillXy);
        float2 waterXy = (scrolledXy - stillXy) * 0.5 + stillXy;
        float waterZ = (stillZ - 1.0) + (scrolledZ - stillZ) * 0.5;
        float waterStrength = ((1.0 - powExp2(1.0 - abs(gDotV), 3.0)) * waterMask.x) * mat(WaterFlowNormalIntensity);
        float3 withWater = float3(waterStrength * waterXy.x + baseXy.x, waterStrength * waterXy.y + baseXy.y,
                                  (baseZ + 1.0) + waterStrength * waterZ);

        float roughMap = sampleMap(roughness, uv0.xy).x;

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = ((mat(WaterRoughnessBlend) * waterMask.x) * (mat(WaterRoughness) - roughMap) + roughMap) *
                      (wet * (metalMap * asfloat(0x3D1374BBu) + asfloat(0xBDF5C290u)) + 1.0);
        s.metal = boostedMetal(metalMap);
        s.ao = mat(AOMultiplier) * sampleMap(ao, i.texcoord12().zw).x;
        s.viewNormal = mul(rsqrt(dot(withWater, withWater)) * withWater, tbn);
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (hit.emission() + glow) + (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = 1.0;
        return s;
    }
};
