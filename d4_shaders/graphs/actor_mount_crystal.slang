// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' crystal (`mount_opaque_crystal` and its alpha test): the hero's crystal
// (its faceted normal, sun highlight and sparkles) over the mount's surface, the
// vertex colour and the death darkening; no blood, hit flash or sharpen.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The hero crystal's layout but for metal and the bump (TEXCOORD12) and AO and albedo
/// (13).
public struct MountCrystal : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = i.texcoord12(), uvB = i.texcoord13(), uvC = i.texcoord14(), uvD = i.texcoord15();
        float4 uvE = i.texcoord16(), uvF = i.texcoord17();
        float vertexMask = i.texcoord11().z;

        // The crystal normal, its map pushed along the view by the bump height, laid
        // over the base normal and cut to facets by the quantize value.
        float3 tanView = tangentView(-viewPos, geomNormal, tangent);
        float invLenView = rsqrt(dot(tanView, tanView));
        float bump = mat(BumpHeight) - 0.5;
        float2 uvBump = float2(uvA.z + ((tanView.x * 0.0500000007) * bump) * invLenView,
                               uvA.w - ((bump * 0.0500000007) * tanView.y) * invLenView);
        float2 crystalXy = sampleMap(tex49, uvBump).xy * 2.0 - 1.0;
        float2 baseXy = sampleMap(normal, uvC.xy).xy * 2.0 - 1.0;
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

        actor::DetailSets sets = actor::DetailSets(uvE.xy, uvC.zw, uvD.xy, uvD.zw);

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

        // Sparkles: 202 times the parallax layer, pushed by its depth along the view.
        float depth = (mat(Emissive3ParallaxDepth) - 0.5) * 0.0500000007;
        float2 uvSparkle = float2(uvF.z + (depth * tanView.x) * invLenView, uvF.w - (depth * tanView.y) * invLenView);
        float sparkle = ((sampleMap(tex202, uvF.xy).x * env) * sampleMap(tex203, uvSparkle).x) * mat(SparklingEmissiveMultiplier);

        float4 albedoMap = sampleMap(albedo, uvB.zw);
        float3 lifted = saturate(albedoMap.xyz * facetFresnel + albedoMap.xyz);
        float3 highlightColor = mat(UseCustomColorForHighlight) > 0.5 ? mat(ReflectionHighlightColor).xyz : scene::sunColor();
        float3 crystalColor = ((lifted - albedoMap.xyz) + (highlightColor - lifted) * saturate(bonus)) * crystalMask +
                              albedoMap.xyz;

        actor::Dye dye = actor::Dye(uv0.xy, sets.mask, crystalColor, sampleMap(roughness, uv0.xy).x);

        // Emission: the mask leaning to the highlight and the sparkles where the crystal
        // is, the fresnel-weighted map and the colour.
        float glowMask = ((env - emMask) + sparkle) * crystalMask + emMask;
        float emMap = actor::emissiveMap(uvE.zw, gDotV);
        float3 emColor = actor::emissiveColor(objectPos, i.texcoord18().xy, D4_MATTEX_EMISSIVE);
        float roughDetail = sets.roughnessMount(dye.roughness);

        // The override colour on the rim, before the vertex colour and the wetness.
        float glow = actor::rimGlow(normalize(viewNormal), actor::boundsHeight(objectPos));
        float4 overrideColor = actor::overrideColor();
        float3 color = lerp(dye.over(crystalColor), emColor,
                            mat(EmissiveColorLerp) * glowMask + emMap);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : sampleMap(metal, uvA.xy).x;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        float ao = sampleMap(ao, uvB.xy).x;
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0.xy));
        float3 nFrost = frost.normal(n, objectPos);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), gActor[59].x);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(roughDetail * wet.smoothing(metalness));
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrost, tbn);
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (emMap + glowMask)) * mat(EmissiveMultiplier) + glow) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
