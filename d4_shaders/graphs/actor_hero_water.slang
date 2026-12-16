// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' flowing water (`hero_opaque_waterFlow` and its alpha test): the hero
// surface under a water normal, read twice (once scrolled) and refracting the maps' UVs
// where a mask allows, its albedo turned iridescent first.

implementing d4_shaders;
using namespace diablo4;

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
public struct HeroWaterFlow<D : IHeroDissolve> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float4 uvA = i.texcoord11(), uvB = i.texcoord12();
        float4 uvC = float4(i.texcoord13().zw, i.texcoord14().xy), uvD = float4(i.texcoord14().zw, i.texcoord15().xy);
        float4 uvE = float4(i.texcoord15().zw, i.texcoord16().zw);
        float vertexMask = i.texcoord10().z;

        // The water normal: its map read scrolled and still, halfway between.
        float useSecond = mat(Normal4UVSet) < 0.5 ? 0.0 : 1.0;
        float2 uvWater = (i.texcoord13().xy - uvB.xy) * useSecond + uvB.xy;
        float2 waterXy1 =
            sampleMap(tex50, float2(uvWater.x, uvWater.y + scene::time() * mat(WaterFlowSecondaryScrollSpeed))).xy * 2.0 - 1.0;
        float waterZ1 = normalZ(waterXy1);
        float2 waterXy2 = sampleMap(tex50, uvWater).xy * 2.0 - 1.0;
        float waterZ2 = normalZ(waterXy2);
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float2 waterXy = (waterXy1 - waterXy2) * 0.5 + waterXy2;
        float waterZ = (waterZ2 - 1.0) + (waterZ1 - waterZ2) * 0.5;
        float gDotV = dot(viewVec, normalize(geomNormal));

        // The refraction: the water's lean, by its mask, off grazing views.
        float4 waterMask = sampleMap(tex107, i.texcoord16().xy);
        float refraction = waterMask.x * (1.0 - powExp2(1.0 - abs(gDotV), 3.0));
        float2 offset = float2((mat(WaterFlowRefractionIntensity) * waterXy.x) * refraction,
                               (mat(WaterFlowRefractionIntensity) * waterXy.y) * refraction);

        float2 baseXy = sampleMap(normal, offset + uvB.zw).xy * 2.0 - 1.0;
        float baseZ = normalZ(baseXy);
        float3x3 tbn = i.tangentFrame();
        float3 nvBase = mul(float3(baseXy, baseZ), tbn);

        // The iridescence's band: a fresnel on the base normal leant toward the vertex normal.
        float inverse = asSwitch(mat(IridescentFresnelInverse));
        float power = actor::iridescentPower(mat(IridescentFresnelPower), inverse);
        float3 nIrid = (geomNormal - nvBase) * mat(FresnelVertexNormalInfluence) + nvBase;
        float fresnel = saturate(powExp2(1.0 - dot(viewVec, normalize(nIrid)), power));
        float cut = 1.0 - mat(IridescenceCutoff);
        float waterStrength = mat(WaterFlowNormalIntensity) * refraction;
        fresnel = invertBy(fresnel, inverse);
        float edge = cut * 0.5 * mat(IridescenceCutoffContrast);
        float width = (1.0 - mat(IridescenceCutoffContrast)) * cut;

        // Normal: the base map with the water's added, then each detail set's map laid over it.
        actor::DetailSets sets = actor::DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);
        float3 watered = float3(waterStrength * waterXy.x + baseXy.x, waterStrength * waterXy.y + baseXy.y,
                                (baseZ + 1.0) + waterStrength * waterZ);
        float lo = smoothCurve(saturate(((-1.0 - edge) + fresnel) / width));
        float hi = smoothCurve(saturate((((edge - 1.0) + width) + fresnel) / width));
        float3 n = DetailNormal(watered).overStepwise(sets.normal1()).overStepwise(sets.normal2()).overStepwise(sets.normal3()).unit();
        float3 viewNormal = mul(n, tbn);

        float ao = sampleMap(ao, offset + uvB.zw).x;
        float nDotV = dot(viewVec, normalize(viewNormal));

        // The albedo turned iridescent: its hue shifted and saturation capped by the band
        // and the mask, or a ramp laid over it.
        float3 albedoRaw = sampleMap(albedo, offset + uvA.zw).xyz;
        float metalRaw = sampleMap(metal, offset + uvA.xy).x;
        float3 hsv = rgbToHsv(albedoRaw);
        float shift = ((mat(IridescenceIntensity) * mat(IridescentFresnelSlope)) * (hi - lo)) *
                      sampleMap(worldDyeMask, i.texcoord17().xy).x;
        float cappedSat = (min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)) - hsv.y) * shift + hsv.y;
        float3 irid = hsvToRgb(float3(frac(hsv.x + shift), cappedSat, hsv.z));
        float iridAmount = ((metalRaw - 1.0) * mat(IridescentMetalFactor) + 1.0) * waterMask.y;
        float rampU = mat(IridescentColorGradientBoost) * shift;
        float3 rampColor = sampleMapWith(tex89, rampSampler, float2(rampU, rampU)).xyz;
        float3 albedoMap = mat(IridescentColorType) == IridescentColor.Ramp ? lerp(albedoRaw, rampColor, shift)
                                                           : lerp(albedoRaw, irid, iridAmount);

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0));

        // The dye, over the water's roughness: the material's, by the mask, at the water.
        float roughMap = sampleMap(roughness, offset + uv0).x;
        actor::Dye dye = actor::Dye(uv0, sets.mask, albedoMap,
                          (mat(WaterRoughnessBlend) * waterMask.x) * (mat(WaterRoughness) - roughMap) + roughMap);

        // Emission: the mask at the refracted UV, the fresnel-weighted map and the colour.
        float mask = sampleMap(tex86, offset + uv0).x;
        float twoSided = mat(FresnelDoubleSided);
        float emMap = actor::emissiveMap(uvE.xy, gDotV);

        float roughDetail = sets.roughness(dye.roughness);
        float3 nFrosted = frost.normal(n, objectPos);
        float emLerp = mask * mat(EmissiveColorLerp) + emMap;
        float3 emColor = actor::emissiveColor(objectPos, uvE.zw, D4_MATTEX_EMISSIVE);
        float3 base = dye.over(albedoMap);
        float3 nvFrosted = mul(nFrosted, tbn);
        float chrFresnel = ((sampleMap(worldDyeMask, uv0).x *
                             actor::fresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = lerp(base, emColor, emLerp);
        float3 nvFrostedUnit = normalize(nvFrosted);
        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : metalRaw;
        float metalness = metalMap - metalMap * blood.cover;
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        float height = actor::boundsHeight(objectPos);
        color = blood.albedo(color);
        float glowBefore = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();
        color = lerp(color, over.xyz, over.w * glowBefore);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float highlightFresnel = actor::highlightFresnel(gDotV);
        float3 highlight = actor::highlightColor() * highlightFresnel;
        color = hit.over(color) * wet.darkening(metalness);
        float glow = actor::rimGlow(nvFrostedUnit, height);
        float3 lit = actor::highlighted(frost.albedo(color), highlight);
        float roughWet = wet.smoothing(metalness) * blood.roughness(roughDetail);

        actor::Surface s;
        s.albedo = lerp(lit, over.xyz, over.w * glow);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                              blood.emissionScale() +
                          glowBefore) +
                             hit.emission()) /
                         readExposure(tex151, exposureSampler) +
                     glow;
        s.visible = fadeKept(i);
        s.alpha = D.alpha(sampleMap(albedo, offset + uvA.zw).w, actor::boundsAngle(objectPos), i);
        return s;
    }
};
