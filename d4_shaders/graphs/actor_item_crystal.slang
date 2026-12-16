// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `item_opaque_pbr_crystal`: the hero's crystal (its faceted normal, sun highlight and
// sparkles) over the item's surface; no AO map.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and the bump in TEXCOORD10, albedo and normal in 11, the detail sets in 12 and
/// 13 (the dye mask last), the opacity mask and emissive map in 14, the sparkles in 15
/// and the emissive colour in 16.
public struct ItemCrystal : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = i.texcoord10(), uvB = i.texcoord11(), uvC = i.texcoord12(), uvD = i.texcoord13();
        float4 uvE = i.texcoord14(), uvF = i.texcoord15();

        // The crystal normal, its map pushed along the view by the bump height, laid
        // over the base normal and cut to facets by the quantize value.
        float3 tanView = tangentView(-viewPos, geomNormal, tangent);
        float invLenView = rsqrt(dot(tanView, tanView));
        float bump = mat(BumpHeight) - 0.5;
        float2 uvBump = float2(uvA.z + ((tanView.x * 0.0500000007) * bump) * invLenView,
                               uvA.w - ((bump * 0.0500000007) * tanView.y) * invLenView);
        float2 crystalXy = sampleMap(tex49, uvBump).xy * 2.0 - 1.0;
        float2 baseXy = sampleMap(normal, uvB.zw).xy * 2.0 - 1.0;
        float crystalZ = normalZ(crystalXy);
        float baseZ = normalZ(baseXy);
        float crystalStrength = mat(CrystalNormalIntensity);
        float3 sum = float3(baseXy.x + crystalXy.x * crystalStrength, baseXy.y + crystalXy.y * crystalStrength,
                            ((crystalZ - 1.0) * crystalStrength + 1.0) + baseZ);
        float3 crystal = rsqrt(dot(sum, sum)) * sum;
        float3 facet = floor(crystal * mat(QuantizeValue)) / max(mat(QuantizeValue), 0.00999999978);

        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy;
        float emMask = sampleMap(tex86, uvEm).x;
        float crystalMask = saturate(emMask + mat(CrystalMaskBias));

        actor::DetailSets sets = actor::DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the crystal over the base where the mask is, then each detail set's.
        float3 baseN = lerp(float3(baseXy, baseZ), crystal, crystalMask);
        float3 n = sets.laidStepwise(baseN);

        float3x3 tbn = i.tangentFrame();
        float3 nvFacet = mul(facet, tbn);
        float3 viewNormal = mul(n, tbn);
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float twoSided = mat(FresnelDoubleSided);
        float facetFresnel = actor::fresnel(dot(viewVec, normalize(nvFacet)), twoSided, mat(FresnelPower), mat(FresnelSlope));
        float gDotV = dot(viewVec, normalize(geomNormal));

        // The facets' highlight and the bonus fresnel, as the hero's.
        float facing = dot(normalize(scene::sunDirection() + viewDir), facet);
        float sun = saturate(scene::sunStrength() * 0.5 - 1.0);
        float sunFade = (smoothCurve(sun) - 1.0) * mat(EnvHighlightAlphaSunInfluence) + 1.0;
        float inverse = asSwitch(mat(FresnelInverse));
        float bonusFresnel = invertBy(facetFresnel, inverse);
        float bonus = bonusFresnel < mat(EnvBonusFresnelSize) ? 0.0 : 1.0;
        float env = ((mat(EnvEmissiveInner) + (mat(EnvHighlightMultiplier) * (facing < mat(EnvHighlightSize) ? 0.0 : 1.0)) *
                                                  sunFade) +
                     (mat(EnvEmissiveOuter) - mat(EnvEmissiveInner)) * facetFresnel) +
                    mat(EnvBonusFresnelMult) * bonus;

        float depth = (mat(Emissive3ParallaxDepth) - 0.5) * 0.0500000007;
        float2 uvSparkle = float2(uvF.z + (depth * tanView.x) * invLenView, uvF.w - (depth * tanView.y) * invLenView);
        float sparkle = ((sampleMap(tex202, uvF.xy).x * env) * sampleMap(tex203, uvSparkle).x) * mat(SparklingEmissiveMultiplier);

        float4 albedoMap = sampleMap(albedo, uvB.xy);
        float3 lifted = saturate(albedoMap.xyz * facetFresnel + albedoMap.xyz);
        float3 highlightColor = mat(UseCustomColorForHighlight) > 0.5 ? mat(ReflectionHighlightColor).xyz : scene::sunColor();
        float3 crystalColor = ((lifted - albedoMap.xyz) + (highlightColor - lifted) * saturate(bonus)) * crystalMask +
                              albedoMap.xyz;

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // Emission: the mask leaning to the highlight and the sparkles where the crystal
        // is (optionally sharpened), the fresnel-weighted map and the colour.
        float glowMask = ((env - emMask) + sparkle) * crystalMask + emMask;
        float sharpen = min(mat(EmissiveSharpenMiddleValue), mat(EmissiveSharpenWidth));
        float mask = mat(UseSharpen) > 0.5 ? saturate(((glowMask - mat(EmissiveSharpenMiddleValue)) + sharpen) / (sharpen * 2.0))
                                           : glowMask;
        float emMap = actor::emissiveMap(uvE.zw, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(objectPos, i.texcoord16().xy, D4_MATTEX_EMISSIVE);

        // The item's: blood, the override colour on the rim, the hit flash, the highlight
        // and a hostile player's red.
        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        float4 hitFlash = actor::hitFlash();
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float highlightFresnel = powExp2(1.0 - gDotV, hitFlash.y);
        float metalMap = sampleMap(metal, uvA.xy).x;
        float metalness = metalMap - metalMap * blood.cover;
        float3 unitViewNormal = normalize(viewNormal);
        float glow = actor::rimGlow(unitViewNormal, actor::boundsHeight(objectPos));
        float4 overrideColor = actor::overrideColor();

        float3 color = lerp(crystalColor, emColor, emLerp);
        color = blood.albedo(color);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float emission = actor::itemEmission(mask + emMap, blood, glow, hit, highlightFresnel);
        float3 lit = hit.over(color) +
                     (actor::highlightColor() * highlightFresnel) * actor::highlightAlbedoWeight();

        float rim = 1.0 - abs(gDotV);
        float rimSq = rim * rim;
        float pvp = saturate(rimSq + emission * mat(PvPEmissiveTintFactor)) * actor::pvpTint();

        float roughDetail = sets.roughness(sampleMap(roughness, uv0.xy).x);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Item);

        actor::Surface s;
        s.metal = boostedMetal(metalness);
        s.albedo = actor::pvpTinted(lit, pvp);
        s.roughness = blood.roughness(roughDetail) * wet.smoothing(metalness);
        s.ao = 1.0;
        s.viewNormal = viewNormal;
        s.emission = mat(PvPGlowIntensity) * rimSq * actor::pvpTint() + emission;
        s.visible = fadeKept(i);
        s.alpha = sampleMap(tex87, uvE.xy).x * albedoMap.w;
        return s;
    }
};
