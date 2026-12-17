// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `item_opaque_pbr_crystal`: the hero's crystal (its faceted normal, sun highlight and
// sparkles) over the item's surface; no AO map.

#include "prelude.slangh"

struct ItemCrystalUvs
{
    float2 metal, bump, albedo, normal, detail1, detail2, detail3, dyeMask, opacity, emissive, sparkleMask;
    float2 sparkle, emissiveColor;
    [ForceInline] __init(Interpolants i)
    {
        split(i.texcoord10(), metal, bump);
        split(i.texcoord11(), albedo, normal);
        split(i.texcoord12(), detail1, detail2);
        split(i.texcoord13(), detail3, dyeMask);
        split(i.texcoord14(), opacity, emissive);
        split(i.texcoord15(), sparkleMask, sparkle);
        emissiveColor = i.texcoord16().xy;
    }
};

/// Metal and the bump in TEXCOORD10, albedo and normal in 11, the detail sets in 12 and
/// 13 (the dye mask last), the opacity mask and emissive map in 14, the sparkles in 15
/// and the emissive colour in 16.
public struct ItemCrystal : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        ItemCrystalUvs uv = ItemCrystalUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();

        // The crystal normal, its map pushed along the view by the bump height, laid
        // over the base normal and cut to facets by the quantize value.
        float3 tanView = tangentView(-px.viewPos, px.geomNormal, tangent);
        float invLenView = rsqrt(dot(tanView, tanView));
        float bump = mat(BumpHeight) - 0.5;
        float2 uvBump = float2(uv.bump.x + ((tanView.x * kCrystalParallaxDepth) * bump) * invLenView,
                               uv.bump.y - ((bump * kCrystalParallaxDepth) * tanView.y) * invLenView);
        float2 crystalXy = toSigned(sampleMap(actor::crystalNormalMap, uvBump).xy);
        float2 baseXy = toSigned(sampleMap(normal, uv.normal).xy);
        float crystalZ = normalZ(crystalXy);
        float baseZ = normalZ(baseXy);
        float crystalStrength = mat(CrystalNormalIntensity);
        float3 sum = float3(baseXy.x + crystalXy.x * crystalStrength, baseXy.y + crystalXy.y * crystalStrength,
                            ((crystalZ - 1.0) * crystalStrength + 1.0) + baseZ);
        float3 crystal = rsqrt(dot(sum, sum)) * sum;
        float3 facet = floor(crystal * mat(QuantizeValue)) / max(mat(QuantizeValue), kCrystalQuantizeMin);

        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy;
        float emMask = sampleMap(emissiveMaskMap, uvEm).x;
        float crystalMask = saturate(emMask + mat(CrystalMaskBias));

        actor::DetailSets sets = actor::DetailSets(uv.dyeMask, uv.detail1, uv.detail2, uv.detail3);

        // Normal: the crystal over the base where the mask is, then each detail set's.
        float3 baseN = lerp(float3(baseXy, baseZ), crystal, crystalMask);
        float3 n = sets.laidStepwise(baseN);

        float3 nvFacet = mul(facet, px.tbn);
        float3 viewNormal = mul(n, px.tbn);
        float twoSided = mat(FresnelDoubleSided);
        float facetFresnel = actor::fresnel(dot(px.viewVec, normalize(nvFacet)), twoSided, mat(FresnelPower),
                                            mat(FresnelSlope));

        // The facets' highlight and the bonus fresnel, as the hero's.
        float facing = dot(normalize(scene::sunDirection() + px.viewDir), facet);
        float sun = saturate(scene::sunStrength() * 0.5 - 1.0);
        float sunFade = (smoothCurve(sun) - 1.0) * mat(EnvHighlightAlphaSunInfluence) + 1.0;
        float inverse = asSwitch(mat(FresnelInverse));
        float bonusFresnel = invertBy(facetFresnel, inverse);
        float bonus = bonusFresnel < mat(EnvBonusFresnelSize) ? 0.0 : 1.0;
        float env =
            ((mat(EnvEmissiveInner) + (mat(EnvHighlightMultiplier) * (facing < mat(EnvHighlightSize) ? 0.0 : 1.0)) *
                                                  sunFade) +
                     (mat(EnvEmissiveOuter) - mat(EnvEmissiveInner)) * facetFresnel) +
                    mat(EnvBonusFresnelMult) * bonus;

        float depth = (mat(Emissive3ParallaxDepth) - 0.5) * kCrystalParallaxDepth;
        float2 uvSparkle = float2(uv.sparkle.x + (depth * tanView.x) * invLenView, uv.sparkle.y - (depth * tanView.y) * invLenView);
        float sparkle = ((sampleMap(actor::sparkleMaskMap, uv.sparkleMask).x * env) *
                         sampleMap(actor::sparkleNoiseMap, uvSparkle).x) * mat(SparklingEmissiveMultiplier);

        float4 albedoMap = sampleMap(albedo, uv.albedo);
        float3 lifted = saturate(albedoMap.xyz * facetFresnel + albedoMap.xyz);
        float3 highlightColor = matOn(UseCustomColorForHighlight) ? mat(ReflectionHighlightColor).xyz :
                                scene::sunColor();
        float3 crystalColor = ((lifted - albedoMap.xyz) + (highlightColor - lifted) * saturate(bonus)) * crystalMask +
                              albedoMap.xyz;

        // Emission: the mask leaning to the highlight and the sparkles where the crystal
        // is (optionally sharpened), the fresnel-weighted map and the colour.
        float glowMask = ((env - emMask) + sparkle) * crystalMask + emMask;
        float sharpen = min(mat(EmissiveSharpenMiddleValue), mat(EmissiveSharpenWidth));
        float mask = matOn(UseSharpen) ?
                     saturate(((glowMask - mat(EmissiveSharpenMiddleValue)) + sharpen) / (sharpen * 2.0))
                                           : glowMask;
        actor::Emissive em = actor::Emissive(mask, px, uv.emissive, uv.emissiveColor);

        // The item's: blood, the override colour on the rim, the hit flash, the highlight
        // and a hostile player's red.
        actor::Blood blood = px.blood();
        float4 hitFlash = actor::hitFlash();
        actor::HitFlash hit = px.hit(viewNormal);
        float highlightFresnel = powExp2(1.0 - px.gDotV, hitFlash.y);
        float metalMap = sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        float3 unitViewNormal = normalize(viewNormal);
        float glow = actor::rimGlow(unitViewNormal, actor::boundsHeight(px.objectPos));
        float4 overrideColor = actor::overrideColor();

        float3 color = em.over(crystalColor);
        color = blood.albedo(color);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float emission = actor::itemEmission(mask + em.map, blood, glow, hit, highlightFresnel);
        float3 lit = hit.over(color) +
                     (actor::highlightColor() * highlightFresnel) * actor::highlightAlbedoWeight();

        float rim = 1.0 - abs(px.gDotV);
        float rimSq = rim * rim;
        float pvp = saturate(rimSq + emission * mat(PvPEmissiveTintFactor)) * actor::pvpTint();

        float roughDetail = sets.roughness(sampleMap(roughness, px.uv0.xy).x);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Item);

        actor::Surface s;
        s.metal = boostedMetal(metalness);
        s.albedo = actor::pvpTinted(lit, pvp);
        s.roughness = blood.roughness(roughDetail) * wet.smoothing(metalness);
        s.ao = 1.0;
        s.viewNormal = viewNormal;
        s.emission = mat(PvPGlowIntensity) * rimSq * actor::pvpTint() + emission;
        s.visible = fadeKept(i);
        s.alpha = sampleMap(actor::opacityMap, uv.opacity).x * albedoMap.w;
        return s;
    }
};
