// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `item_opaque_pbr_crystal`: the hero's crystal (its faceted normal, sun highlight and
// sparkles) over the item's surface; no AO map.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and the bump in TEXCOORD10, albedo and normal in 11, the detail sets in 12 and
/// 13 (the dye mask last), the opacity mask and emissive map in 14, the sparkles in 15
/// and the emissive colour in 16.
public struct ItemCrystal : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = i.texcoord10(), uvB = i.texcoord11(), uvC = i.texcoord12(), uvD = i.texcoord13();
        float4 uvE = i.texcoord14(), uvF = i.texcoord15();

        // The crystal normal, its map pushed along the view by the bump height, laid
        // over the base normal and cut to facets by the quantize value.
        float3 tanView = d4TangentView(-p, g, t);
        float invLenView = rsqrt(dot(tanView, tanView));
        float bump = mat(BumpHeight) - 0.5;
        float2 uvBump = float2(uvA.z + ((tanView.x * 0.0500000007) * bump) * invLenView,
                               uvA.w - ((bump * 0.0500000007) * tanView.y) * invLenView);
        float2 crystalXy = d4Sample(tex49, uvBump).xy * 2.0 - 1.0;
        float2 baseXy = d4Sample(normal, uvB.zw).xy * 2.0 - 1.0;
        float crystalZ = d4NormalZ(crystalXy);
        float baseZ = d4NormalZ(baseXy);
        float crystalStrength = mat(CrystalNormalIntensity);
        float3 sum = float3(baseXy.x + crystalXy.x * crystalStrength, baseXy.y + crystalXy.y * crystalStrength,
                            ((crystalZ - 1.0) * crystalStrength + 1.0) + baseZ);
        float3 crystal = rsqrt(dot(sum, sum)) * sum;
        float3 facet = floor(crystal * mat(QuantizeValue)) / max(mat(QuantizeValue), 0.00999999978);

        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;
        float emMask = d4Sample(tex86, uvEm).x;
        float crystalMask = saturate(emMask + mat(CrystalMaskBias));

        D4DetailSets sets = D4DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the crystal over the base where the mask is, then each detail set's.
        float3 baseN = lerp(float3(baseXy, baseZ), crystal, crystalMask);
        float3 n = sets.laidStepwise(baseN);

        float3x3 tbn = i.tangentFrame();
        float3 nvFacet = mul(facet, tbn);
        float3 nv = mul(n, tbn);
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float twoSided = mat(FresnelDoubleSided);
        float facetFresnel = d4ActorFresnel(dot(v, normalize(nvFacet)), twoSided, mat(FresnelPower), mat(FresnelSlope));
        float gDotV = dot(v, normalize(g));

        // The facets' highlight and the bonus fresnel, as the hero's.
        float facing = dot(normalize(d4SunDirection() + vd), facet);
        float sun = saturate(d4SunStrength() * 0.5 - 1.0);
        float sunFade = (d4SmoothCurve(sun) - 1.0) * mat(EnvHighlightAlphaSunInfluence) + 1.0;
        float inverse = d4Switch(mat(FresnelInverse));
        float bonusFresnel = d4InvertBy(facetFresnel, inverse);
        float bonus = bonusFresnel < mat(EnvBonusFresnelSize) ? 0.0 : 1.0;
        float env = ((mat(EnvEmissiveInner) + (mat(EnvHighlightMultiplier) * (facing < mat(EnvHighlightSize) ? 0.0 : 1.0)) *
                                                  sunFade) +
                     (mat(EnvEmissiveOuter) - mat(EnvEmissiveInner)) * facetFresnel) +
                    mat(EnvBonusFresnelMult) * bonus;

        float depth = (mat(Emissive3ParallaxDepth) - 0.5) * 0.0500000007;
        float2 uvSparkle = float2(uvF.z + (depth * tanView.x) * invLenView, uvF.w - (depth * tanView.y) * invLenView);
        float sparkle = ((d4Sample(tex202, uvF.xy).x * env) * d4Sample(tex203, uvSparkle).x) * mat(SparklingEmissiveMultiplier);

        float4 albedoMap = d4Sample(albedo, uvB.xy);
        float3 lifted = saturate(albedoMap.xyz * facetFresnel + albedoMap.xyz);
        float3 highlightColor = mat(UseCustomColorForHighlight) > 0.5 ? mat(ReflectionHighlightColor).xyz : d4SunColor();
        float3 crystalColor = ((lifted - albedoMap.xyz) + (highlightColor - lifted) * saturate(bonus)) * crystalMask +
                              albedoMap.xyz;

        float flash = d4HitFlashFresnel(nv, g, vd);

        // Emission: the mask leaning to the highlight and the sparkles where the crystal
        // is (optionally sharpened), the fresnel-weighted map and the colour.
        float glowMask = ((env - emMask) + sparkle) * crystalMask + emMask;
        float sharpen = min(mat(EmissiveSharpenMiddleValue), mat(EmissiveSharpenWidth));
        float mask = mat(UseSharpen) > 0.5 ? saturate(((glowMask - mat(EmissiveSharpenMiddleValue)) + sharpen) / (sharpen * 2.0))
                                           : glowMask;
        float emMap = d4ActorEmissiveMap(uvE.zw, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, i.texcoord16().xy, D4_MATTEX_EMISSIVE);

        // The item's: blood, the override colour on the rim, the hit flash, the highlight
        // and a hostile player's red.
        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float4 hitFlash = d4HitFlash();
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float highlightFresnel = d4Pow(1.0 - gDotV, hitFlash.y);
        float metalMap = d4Sample(metal, uvA.xy).x;
        float metalness = metalMap - metalMap * blood;
        float3 nvUnit = normalize(nv);
        float glow = d4ActorRimGlow(nvUnit, d4BoundsHeight(obj));
        float4 overrideColor = d4ActorOverrideColor();

        float3 color = lerp(crystalColor, emColor, emLerp);
        color = lerp(color, mat(BloodColor).xyz, blood);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float emission = d4ItemEmission(mask + emMap, blood, glow, hit, highlightFresnel);
        float3 lit = hit.over(color) +
                     (d4HighlightColor() * highlightFresnel) * d4HighlightAlbedoWeight();

        float rim = 1.0 - abs(gDotV);
        float rimSq = rim * rim;
        float pvp = saturate(rimSq + emission * mat(PvPEmissiveTintFactor)) * d4PvpTint();

        float roughDetail = sets.roughness(d4Sample(roughness, uv0.xy).x);
        float wet = d4ActorWetness();

        D4ActorSurface s;
        s.metal = d4BoostedMetal(metalness);
        s.albedo = d4PvpTinted(lit, pvp);
        s.roughness = d4BloodiedRoughness(roughDetail, blood) * d4WetRoughnessItem(metalness, wet);
        s.ao = 1.0;
        s.viewNormal = nv;
        s.emission = mat(PvPGlowIntensity) * rimSq * d4PvpTint() + emission;
        s.visible = d4FadeKept(i);
        s.alpha = d4Sample(tex87, uvE.xy).x * albedoMap.w;
        return s;
    }
};
