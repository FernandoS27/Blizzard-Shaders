// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' flowing water (`hero_opaque_waterFlow` and its alpha test): the hero
// surface under a water normal, read twice (once scrolled) and refracting the maps' UVs
// where a mask allows, its albedo turned iridescent first.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

// The water normal map (50).
#ifdef D4_VK_BINDINGS
#define D4_HERO_WATER_ROLE(id) \
    [[vk::binding(D4_VK_T_tex##id, 1)]] Texture2D<float4> tex##id : register(D4_T_tex##id);
#else
#define D4_HERO_WATER_ROLE(id) \
    Texture2D<float4> tex##id : register(D4_T_tex##id);
#endif
#ifndef D4_T_tex50
#define D4_T_tex50 t0
#endif
D4_HERO_WATER_ROLE(50)

/// Metal and albedo in TEXCOORD11, the water and the normal (and AO) in 12, the water's
/// second set and the detail sets in 13 to 15, the water mask and emissive colour in 16,
/// the iridescence mask in 17.
public struct HeroWaterFlow<D : IHeroDissolve> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float4 uvA = i.texcoord11(), uvB = i.texcoord12();
        float4 uvC = float4(i.texcoord13().zw, i.texcoord14().xy), uvD = float4(i.texcoord14().zw, i.texcoord15().xy);
        float4 uvE = float4(i.texcoord15().zw, i.texcoord16().zw);
        float vertexMask = i.texcoord10().z;

        // The water normal: its map read scrolled and still, halfway between.
        float useSecond = mat(Normal4UVSet) < 0.5 ? 0.0 : 1.0;
        float2 uvWater = (i.texcoord13().xy - uvB.xy) * useSecond + uvB.xy;
        float2 waterXy1 =
            d4Sample(tex50, float2(uvWater.x, uvWater.y + d4Time() * mat(WaterFlowSecondaryScrollSpeed))).xy * 2.0 - 1.0;
        float waterZ1 = d4NormalZ(waterXy1);
        float2 waterXy2 = d4Sample(tex50, uvWater).xy * 2.0 - 1.0;
        float waterZ2 = d4NormalZ(waterXy2);
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float2 waterXy = (waterXy1 - waterXy2) * 0.5 + waterXy2;
        float waterZ = (waterZ2 - 1.0) + (waterZ1 - waterZ2) * 0.5;
        float gDotV = dot(v, normalize(g));

        // The refraction: the water's lean, by its mask, off grazing views.
        float4 waterMask = d4Sample(tex107, i.texcoord16().xy);
        float refraction = waterMask.x * (1.0 - d4Pow(1.0 - abs(gDotV), 3.0));
        float2 offset = float2((mat(WaterFlowRefractionIntensity) * waterXy.x) * refraction,
                               (mat(WaterFlowRefractionIntensity) * waterXy.y) * refraction);

        float2 baseXy = d4Sample(normal, offset + uvB.zw).xy * 2.0 - 1.0;
        float baseZ = d4NormalZ(baseXy);
        float3x3 tbn = i.tangentFrame();
        float3 nvBase = mul(float3(baseXy, baseZ), tbn);

        // The iridescence's band: a fresnel on the base normal leant toward the vertex normal.
        float inverse = d4Switch(mat(IridescentFresnelInverse));
        float power = d4IridescentPower(mat(IridescentFresnelPower), inverse);
        float3 nIrid = (g - nvBase) * mat(FresnelVertexNormalInfluence) + nvBase;
        float fresnel = saturate(d4Pow(1.0 - dot(v, normalize(nIrid)), power));
        float cut = 1.0 - mat(IridescenceCutoff);
        float waterStrength = mat(WaterFlowNormalIntensity) * refraction;
        fresnel = d4InvertBy(fresnel, inverse);
        float edge = cut * 0.5 * mat(IridescenceCutoffContrast);
        float width = (1.0 - mat(IridescenceCutoffContrast)) * cut;

        // Normal: the base map with the water's added, then each detail set's map laid over it.
        D4DetailSets sets = D4DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);
        float3 watered = float3(waterStrength * waterXy.x + baseXy.x, waterStrength * waterXy.y + baseXy.y,
                                (baseZ + 1.0) + waterStrength * waterZ);
        float lo = d4SmoothCurve(saturate(((-1.0 - edge) + fresnel) / width));
        float hi = d4SmoothCurve(saturate((((edge - 1.0) + width) + fresnel) / width));
        float3 n = D4DetailNormal(watered).overStepwise(sets.normal1()).overStepwise(sets.normal2()).overStepwise(sets.normal3()).unit();
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, offset + uvB.zw).x;
        float nDotV = dot(v, normalize(nv));

        // The albedo turned iridescent: its hue shifted and saturation capped by the band
        // and the mask, or a ramp laid over it.
        float3 albedoRaw = d4Sample(albedo, offset + uvA.zw).xyz;
        float metalRaw = d4Sample(metal, offset + uvA.xy).x;
        float3 hsv = d4RgbToHsv(albedoRaw);
        float shift = ((mat(IridescenceIntensity) * mat(IridescentFresnelSlope)) * (hi - lo)) *
                      d4Sample(worldDyeMask, i.texcoord17().xy).x;
        float cappedSat = (min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)) - hsv.y) * shift + hsv.y;
        float3 irid = d4HsvToRgb(float3(frac(hsv.x + shift), cappedSat, hsv.z));
        float iridAmount = ((metalRaw - 1.0) * mat(IridescentMetalFactor) + 1.0) * waterMask.y;
        float rampU = mat(IridescentColorGradientBoost) * shift;
        float3 rampColor = d4SampleWith(tex89, rampSampler, float2(rampU, rampU)).xyz;
        float3 albedoMap = mat(IridescentColorType) == 1.0 ? lerp(albedoRaw, rampColor, shift)
                                                           : lerp(albedoRaw, irid, iridAmount);

        float flash = d4HitFlashFresnel(nv, g, vd);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0);

        // The dye, over the water's roughness: the material's, by the mask, at the water.
        float roughMap = d4Sample(roughness, offset + uv0).x;
        D4Dye dye = D4Dye(uv0, sets.mask, albedoMap,
                          (mat(WaterRoughnessBlend) * waterMask.x) * (mat(WaterRoughness) - roughMap) + roughMap);

        // Emission: the mask at the refracted UV, the fresnel-weighted map and the colour.
        float mask = d4Sample(tex86, offset + uv0).x;
        float twoSided = mat(FresnelDoubleSided);
        float emMap = d4ActorEmissiveMap(uvE.xy, gDotV);

        float roughDetail = sets.roughness(dye.roughness);
        float3 nFrosted = d4FrostNormal(n, frost, obj);
        float emLerp = mask * mat(EmissiveColorLerp) + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, uvE.zw, D4_MATTEX_EMISSIVE);
        float3 base = dye.over(albedoMap);
        float3 nvFrosted = mul(nFrosted, tbn);
        float chrFresnel = ((d4Sample(worldDyeMask, uv0).x *
                             d4ActorFresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = lerp(base, emColor, emLerp);
        float3 nvFrostedUnit = normalize(nvFrosted);
        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : metalRaw;
        float metalness = metalMap - metalMap * blood;
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        float height = d4BoundsHeight(obj);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float glowBefore = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glowBefore);
        float wet = d4ActorWetness();
        float highlightFresnel = d4ActorHighlightFresnel(gDotV);
        float3 highlight = d4HighlightColor() * highlightFresnel;
        color = hit.over(color) * d4WetDarken(metalness, wet);
        float glow = d4ActorRimGlow(nvFrostedUnit, height);
        float3 lit = d4Highlighted(d4Frosted(color, frost), highlight);
        float roughWet = d4WetRoughness(metalness, wet) * d4BloodiedRoughness(roughDetail, blood);

        D4ActorSurface s;
        s.albedo = lerp(lit, over.xyz, over.w * glow);
        s.roughness = d4FrostedRoughness(roughWet, frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                              d4BloodEmissionScale(blood) +
                          glowBefore) +
                             hit.emission()) /
                         d4Exposure(tex151, exposureSampler) +
                     glow;
        s.visible = d4FadeKept(i);
        s.alpha = D.alpha(d4Sample(albedo, offset + uvA.zw).w, d4BoundsAngle(obj), i);
        return s;
    }
};
