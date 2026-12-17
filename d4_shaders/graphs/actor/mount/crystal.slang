// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' crystal (`mount_opaque_crystal` and its alpha test): the hero's crystal
// (its faceted normal, sun highlight and sparkles) over the mount's surface, the
// vertex colour and the death darkening; no blood, hit flash or sharpen.

#include "prelude.slangh"
struct MountCrystalUvs
{
    float vertexMask;
    float2 metal, bump, ao, albedo, normal, detail1, detail2, detail3, dyeMask, emissive, sparkleMask;
    float2 sparkle, emissiveColor;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        split(i.texcoord12(), metal, bump);
        split(i.texcoord13(), ao, albedo);
        split(i.texcoord14(), normal, detail1);
        split(i.texcoord15(), detail2, detail3);
        split(i.texcoord16(), dyeMask, emissive);
        split(i.texcoord17(), sparkleMask, sparkle);
        emissiveColor = i.texcoord18().xy;
    }
};

/// The hero crystal's layout but for metal and the bump (TEXCOORD12) and AO and albedo
/// (13).
public struct MountCrystal : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MountCrystalUvs uv = MountCrystalUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();
        float vertexMask = uv.vertexMask;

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

        // Sparkles: 202 times the parallax layer, pushed by its depth along the view.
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

        actor::Dye dye = actor::Dye(px.uv0.xy, sets.mask, crystalColor, sampleMap(roughness, px.uv0.xy).x);

        // Emission: the mask leaning to the highlight and the sparkles where the crystal
        // is, the fresnel-weighted map and the colour.
        float glowMask = ((env - emMask) + sparkle) * crystalMask + emMask;
        float emMap = actor::emissiveMap(uv.emissive, px.gDotV);
        float3 emColor = actor::emissiveColor(px.objectPos, uv.emissiveColor, D4_MATTEX_EMISSIVE);
        float roughDetail = sets.roughnessMount(dye.roughness);

        // The override colour on the rim, before the vertex colour and the wetness.
        float glow = px.glow(viewNormal);
        float4 overrideColor = actor::overrideColor();
        float3 color = lerp(dye.over(crystalColor), emColor,
                            mat(EmissiveColorLerp) * glowMask + emMap);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float metalness = matOn(UsesDyeOpacityPackedTexture) ? dye.tex.z : sampleMap(metal, uv.metal).x;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        float ao = sampleMap(ao, uv.ao).x;
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));
        float3 nFrost = frost.normal(n, px.objectPos);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(px.gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathHold());

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(roughDetail * wet.smoothing(metalness));
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrost, px.tbn);
        s.emission = actor::emitted(highlight, (mat(EmissiveTextureMultiplier) * (emMap + glowMask)) *
                                    mat(EmissiveMultiplier) + glow);
        s.visible = fadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
