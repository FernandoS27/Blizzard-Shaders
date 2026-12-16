// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' flowing water (`mount_opaque_waterFlow` and its alpha test): the item's water
// normal, refraction and iridescence under the mount's glass-like tail (dye, rim glow and
// override colour, frost, death), without detail maps.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The water on TEXCOORD12's xy (or 13's), the normal and AO on 12's zw, metal and albedo
/// in 11, the dye mask on 13's zw, the emissive map and colour in 14, the water mask and
/// the iridescence mask in 15, the frost's vertex mask on 10's z.
public struct MountWaterFlow : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float4 tc11 = i.texcoord11(), tc12 = i.texcoord12();
        float vertexMask = i.texcoord10().z;

        // The water normal: its map read scrolled and still, halfway between.
        float uvSwitch = mat(Normal4UVSet) < 0.5 ? 0.0 : 1.0;
        float2 uvWater = (i.texcoord13().xy - tc12.xy) * uvSwitch + tc12.xy;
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
        float4 waterMask = d4Sample(tex107, i.texcoord15().xy);
        float refraction = waterMask.x * (1.0 - d4Pow(1.0 - abs(gDotV), 3.0));
        float2 offset = float2((mat(WaterFlowRefractionIntensity) * waterXy.x) * refraction,
                               (mat(WaterFlowRefractionIntensity) * waterXy.y) * refraction);
        float waterStrength = mat(WaterFlowNormalIntensity) * refraction;

        float2 baseXy = d4Sample(normal, offset + tc12.zw).xy * 2.0 - 1.0;
        float baseZ = d4NormalZ(baseXy);
        float3x3 tbn = i.tangentFrame();
        float3 nvBase = mul(float3(baseXy, baseZ), tbn);
        float3 withWater = float3(waterStrength * waterXy.x + baseXy.x, waterStrength * waterXy.y + baseXy.y,
                                  (baseZ + 1.0) + waterStrength * waterZ);
        float3 n = rsqrt(dot(withWater, withWater)) * withWater;
        float3 nvUnit = normalize(mul(n, tbn));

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
                      d4Sample(worldDyeMask, i.texcoord15().zw).x;

        float4 albedoRaw = d4Sample(albedo, offset + tc11.zw);
        float ao = d4Sample(ao, offset + tc12.zw).x;
        float metalRaw = d4Sample(metal, offset + tc11.xy).x;

        // The dye: as the hero's.

        // The albedo turned iridescent: its hue shifted and saturation capped by the band
        // and the mask, or a ramp laid over it.
        float3 hsv = d4RgbToHsv(albedoRaw.xyz);
        float saturation = (min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)) - hsv.y) * shift + hsv.y;
        float3 irid = d4HsvToRgb(float3(frac(hsv.x + shift), saturation, hsv.z));
        float iridWeight = ((metalRaw - 1.0) * mat(IridescentMetalFactor) + 1.0) * waterMask.y;
        float rampU = mat(IridescentColorGradientBoost) * shift;
        float3 rampColor = d4SampleWith(tex89, rampSampler, float2(rampU, rampU)).xyz;
        float3 albedoMap = mat(IridescentColorType) == 1.0 ? lerp(albedoRaw.xyz, rampColor, shift)
                                                           : lerp(albedoRaw.xyz, irid, iridWeight);

        // The roughness, leant to the water's by the mask.
        float roughMap = d4Sample(roughness, offset + uv0).x;
        D4Dye dye = D4Dye(uv0, d4Sample(tex54, i.texcoord13().zw).x, albedoMap,
                          (mat(WaterRoughnessBlend) * waterMask.x) * (mat(WaterRoughness) - roughMap) + roughMap);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : metalRaw;

        // Emission: the mask at the refracted UV, the fresnel-weighted map and the colour.
        float mask = d4Sample(tex86, offset + uv0).x;
        float emMap = d4ActorEmissiveMap(i.texcoord14().xy, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? HeroEmissiveMapped.color(i.texcoord14().zw, obj, i)
                                                         : mat(EmissiveColor).xyz;
        float glow = d4ActorRimGlow(nvUnit, d4BoundsHeight(obj));
        float4 overrideColor = d4ActorOverrideColor();

        float3 base = dye.over(albedoMap);
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float wet = d4ActorWetness();
        color = d4VertexColorTinted(color, i) * d4WetDarken(metalness, wet);

        // Frost: as the glass's; its ice normal laid over the water's.
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0);
        float2 ice = d4IceTexel(obj);
        float2 iceN = ice * 2.0 - 1.0;
        // Unlike the glass, the ice's offsets are taken from the water normal first.
        float3 toIce = float3((-0.200000003 - n.x) + ice.x * 0.400000006, (-0.200000003 - n.y) + ice.y * 0.400000006,
                              (1.0 - n.z) + (d4NormalZ(iceN) - 1.0) * 0.200000003);
        float3 nFrost = toIce * frost + n;
        color = d4Frosted(color, frost);
        float3 highlight = d4ActorHighlight(gDotV);

        // Dead: darker over the darkening's duration, unless held off (row 59's x).
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4Bloodiness());

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = d4FrostedRoughness(d4WetRoughness(metalness, wet) * dye.roughness, frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrost, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         HeroEmissiveMapped.term(mask, emMap, float4(0.0, 0.0, 0.0, 0.0)) + glow) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = albedoRaw.w;
        return s;
    }
};
