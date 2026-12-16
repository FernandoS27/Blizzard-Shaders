// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The monsters' flowing water (`monster_opaque_waterFlow`): the mount's water normal and
// iridescence without refraction, dye or frost. The iridescence turns the colour after the
// emissive lerp, the rim's override colour and the hit flash, not the albedo.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and AO in TEXCOORD12, albedo and the water's first set in 13, the normal and the
/// water's second set in 14, the emissive map and colour in 15, the water mask and the
/// iridescence mask in 16.
public struct MonsterWaterFlow : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 tc13 = i.texcoord13(), tc14 = i.texcoord14(), tc15 = i.texcoord15(), tc16 = i.texcoord16();

        float2 baseXy = d4Sample(normal, tc14.xy).xy * 2.0 - 1.0;
        float baseZ = d4NormalZ(baseXy);
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(float3(baseXy, baseZ), tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));
        float4 overrideColor = d4ActorOverrideColor();

        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float emMap = d4ActorEmissiveMap(tc15.xy, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, tc15.zw, D4_MATTEX_EMISSIVE);

        // The iridescence's band: a fresnel on the normal leant toward the vertex normal.
        float inverse = d4Switch(mat(IridescentFresnelInverse));
        float power = d4IridescentPower(mat(IridescentFresnelPower), inverse);
        float3 nIrid = (g - nv) * mat(FresnelVertexNormalInfluence) + nv;
        float fresnel = saturate(d4Pow(1.0 - dot(v, normalize(nIrid)), power));
        fresnel = d4InvertBy(fresnel, inverse);
        float cut = 1.0 - mat(IridescenceCutoff);
        float edge = cut * 0.5 * mat(IridescenceCutoffContrast);
        float width = (1.0 - mat(IridescenceCutoffContrast)) * cut;
        float lo = d4SmoothCurve(saturate(((-1.0 - edge) + fresnel) / width));
        float hi = d4SmoothCurve(saturate((((edge - 1.0) + width) + fresnel) / width));
        float shift = ((mat(IridescenceIntensity) * mat(IridescentFresnelSlope)) * (hi - lo)) * d4Sample(worldDyeMask, tc16.zw).x;

        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float metalMap = d4Sample(metal, i.texcoord12().xy).x;

        float3 color = lerp(d4Sample(albedo, tc13.xy).xyz, emColor, emLerp);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        color = hit.over(color);

        // The colour turned iridescent: its hue shifted and saturation capped by the band and
        // the mask, or a ramp laid over it.
        float4 waterMask = d4Sample(tex107, tc16.xy);
        float3 hsv = d4RgbToHsv(color);
        float saturation = (min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)) - hsv.y) * shift + hsv.y;
        float3 irid = d4HsvToRgb(float3(frac(hsv.x + shift), saturation, hsv.z));
        float iridWeight = ((metalMap - 1.0) * mat(IridescentMetalFactor) + 1.0) * waterMask.y;
        float rampU = mat(IridescentColorGradientBoost) * shift;
        float3 rampColor = d4SampleWith(tex89, rampSampler, float2(rampU, rampU)).xyz;
        color = mat(IridescentColorType) == 1.0 ? lerp(color, rampColor, shift) : lerp(color, irid, iridWeight);
        color = d4VertexColorTinted(color, i);
        float wet = d4ActorWetness();
        color = color * ((saturate(1.0 - metalMap * 0.300000012) * -0.649999976) * wet + 1.0);
        float3 highlight = d4ActorHighlight(gDotV);
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4Bloodiness());

        // The water normal: its map read scrolled and still, halfway between, laid on the
        // normal by its mask off grazing views.
        float uvSwitch = mat(Normal4UVSet) < 0.5 ? 0.0 : 1.0;
        float2 uvWater = (tc14.zw - tc13.zw) * uvSwitch + tc13.zw;
        float2 scrolledXy =
            d4Sample(tex50, float2(uvWater.x, uvWater.y + d4Time() * mat(WaterFlowSecondaryScrollSpeed))).xy * 2.0 - 1.0;
        float scrolledZ = d4NormalZ(scrolledXy);
        float2 stillXy = d4Sample(tex50, uvWater).xy * 2.0 - 1.0;
        float stillZ = d4NormalZ(stillXy);
        float2 waterXy = (scrolledXy - stillXy) * 0.5 + stillXy;
        float waterZ = (stillZ - 1.0) + (scrolledZ - stillZ) * 0.5;
        float waterStrength = ((1.0 - d4Pow(1.0 - abs(gDotV), 3.0)) * waterMask.x) * mat(WaterFlowNormalIntensity);
        float3 withWater = float3(waterStrength * waterXy.x + baseXy.x, waterStrength * waterXy.y + baseXy.y,
                                  (baseZ + 1.0) + waterStrength * waterZ);

        float roughMap = d4Sample(roughness, uv0.xy).x;

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = ((mat(WaterRoughnessBlend) * waterMask.x) * (mat(WaterRoughness) - roughMap) + roughMap) *
                      (wet * (metalMap * asfloat(0x3D1374BBu) + asfloat(0xBDF5C290u)) + 1.0);
        s.metal = d4BoostedMetal(metalMap);
        s.ao = mat(AOMultiplier) * d4Sample(ao, i.texcoord12().zw).x;
        s.viewNormal = mul(rsqrt(dot(withWater, withWater)) * withWater, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (hit.emission() + glow) + (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = 1.0;
        return s;
    }
};
