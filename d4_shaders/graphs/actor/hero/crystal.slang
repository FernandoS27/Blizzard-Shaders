// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' crystal (`hero_opaque_crystal` and its alpha test): a faceted crystal
// normal over the base one where the crystal mask is, a highlight where the facets
// face the sun, sparkles behind a parallax layer, and the hero's dyes, detail
// normals, frost, blood and hit flash; and `hero_opaque_alphatest_cloth_crystal`,
// the same with the cloth's sheen and anisotropy.

#include "prelude.slangh"
__include "graphs/actor/hero/cloth";

/// What the crystal does after its lit colour: the albedo and the emission, from the
/// override colour and the two rim glows (of the mapped and the frosted normal), the
/// blood-dimmed emissive term and the hit flash's.
public interface IHeroCrystalFinish
{
    /// Whether the material's sharpen applies to the emission mask.
    static bool sharpens();
    static void finish(inout actor::Surface s, float3 lit, float4 over, float glow, float glowFinal, float emissive,
                       float flashTerm, float3 highlight, float3 viewDir, float3 nvFrostedUnit, Interpolants i);
}

public struct HeroCrystalPlain : IHeroCrystalFinish
{
    public static bool sharpens() { return true; }
    public static void finish(inout actor::Surface s, float3 lit, float4 over, float glow, float glowFinal,
                              float emissive,
                              float flashTerm, float3 highlight, float3 viewDir, float3 nvFrostedUnit, Interpolants i)
    {
        s.albedo = lerp(lit, over.xyz, over.w * glowFinal);
        s.emission = actor::emitted(highlight, (emissive + glow) + flashTerm) + glowFinal;
    }
};

/// `_cloth_crystal`: no sharpen; the cloth's sheen where the cloth mask and the metal
/// leave it.
public struct HeroCrystalCloth : IHeroCrystalFinish
{
    public static bool sharpens() { return false; }
    public static void finish(inout actor::Surface s, float3 lit, float4 over, float glow, float glowFinal,
                              float emissive,
                              float flashTerm, float3 highlight, float3 viewDir, float3 nvFrostedUnit, Interpolants i)
    {
        float3 overlaid = lerp(lit, over.xyz, over.w * glowFinal);
        float3 fuzzy = actor::clothFuzz(overlaid, viewDir, nvFrostedUnit, mat(FuzzyShadingEffect),
                                        mat(FuzzyShadingPower));
        s.albedo = lerp(fuzzy, overlaid,
                        saturate((s.metal + 1.0) - sampleMap(actor::clothMaskMap, actor::PixelLayout.uv0(i).xy).x));
        s.emission = actor::emitted(highlight, (flashTerm + glow) + emissive) + glowFinal;
    }
};

struct HeroCrystalUvs
{
    float vertexMask;
    float2 metal, ao, bump, albedo, normal, detail1, detail2, detail3, dyeMask, emissive, sparkleMask;
    float2 sparkle, emissiveColor;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        split(i.texcoord12(), metal, ao);
        split(i.texcoord13(), bump, albedo);
        split(i.texcoord14(), normal, detail1);
        split(i.texcoord15(), detail2, detail3);
        split(i.texcoord16(), dyeMask, emissive);
        split(i.texcoord17(), sparkleMask, sparkle);
        emissiveColor = i.texcoord18().xy;
    }
};

public struct HeroCrystal<D : IHeroDissolve, C : IHeroCrystalFinish> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        HeroCrystalUvs uv = HeroCrystalUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();
        float vertexMask = uv.vertexMask;

        // The crystal normal, its map pushed along the view by the bump height, laid
        // over the base normal and cut to facets by the quantize value.
        float3 tanView = tangentView(-px.viewPos, px.geomNormal, tangent);
        float invViewLen = rsqrt(dot(tanView, tanView));
        float bump = mat(BumpHeight) - 0.5;
        float2 uvBump = float2(uv.bump.x + ((tanView.x * kCrystalParallaxDepth) * bump) * invViewLen,
                               uv.bump.y - ((bump * kCrystalParallaxDepth) * tanView.y) * invViewLen);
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

        // The facets' highlight: where their normal meets the half vector to the sun,
        // weaker as the sun is; a bonus where the (inverted) facet fresnel is past its size.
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
        float2 uvSparkle = float2(uv.sparkle.x + (depth * tanView.x) * invViewLen, uv.sparkle.y - (depth * tanView.y) * invViewLen);
        float sparkle = ((sampleMap(actor::sparkleMaskMap, uv.sparkleMask).x * env) *
                         sampleMap(actor::sparkleNoiseMap, uvSparkle).x) * mat(SparklingEmissiveMultiplier);

        // Albedo: lifted by the facet fresnel and toward the highlight's colour where
        // the bonus is, where the crystal mask is; then the dye.
        float4 albedoMap = sampleMap(albedo, uv.albedo);
        float3 lifted = saturate(albedoMap.xyz * facetFresnel + albedoMap.xyz);
        float3 highlightColor = matOn(UseCustomColorForHighlight) ? mat(ReflectionHighlightColor).xyz :
                                scene::sunColor();
        float3 crystalColor = ((lifted - albedoMap.xyz) + (highlightColor - lifted) * saturate(bonus)) * crystalMask +
                              albedoMap.xyz;

        actor::Dye dye = actor::Dye(px.uv0.xy, sets.mask, crystalColor, sampleMap(roughness, px.uv0.xy).x);

        // Emission: the mask leaning to the highlight and the sparkles where the crystal
        // is (optionally sharpened), the fresnel-weighted map and the colour.
        float glowMask = ((env - emMask) + sparkle) * crystalMask + emMask;
        float sharpen = min(mat(EmissiveSharpenMiddleValue), mat(EmissiveSharpenWidth));
        float mask = C.sharpens() && matOn(UseSharpen) ?
                     saturate(((glowMask - mat(EmissiveSharpenMiddleValue)) + sharpen) / (sharpen * 2.0))
                                           : glowMask;
        float emMap = actor::emissiveMap(uv.emissive, px.gDotV);
        float3 emColor = actor::emissiveColor(px.objectPos, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        float roughDetail = sets.roughness(dye.roughness);
        float chrFresnel =
            ((sampleMap(worldDyeMask, px.uv0.xy).x *
              actor::fresnel(dot(px.viewVec, normalize(viewNormal)), twoSided, mat(FresnelPower), mat(FresnelSlope))) *
             mat(FresnelStrength)) * roughDetail;
        float3 color = lerp(dye.over(crystalColor), emColor,
                            mask * mat(EmissiveColorLerp) + emMap);
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);

        // Blood, then the override colour by the rim glow of the mapped normal.
        actor::Blood blood = px.blood();
        float height = actor::boundsHeight(px.objectPos);
        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();
        color = blood.albedo(color);
        color = lerp(color, over.xyz, over.w * glow);

        actor::HitFlash hit = px.hit(viewNormal);
        color = hit.over(color);

        float metalMap = matOn(UsesDyeOpacityPackedTexture) ? dye.tex.z : sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = color * wet.darkening(metalness);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        float ao = sampleMap(ao, uv.ao).x;
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));
        float3 nFrosted = frost.normal(n, px.objectPos);
        float3 nvFrosted = mul(nFrosted, px.tbn);
        float3 highlight = actor::highlight(px.gDotV);
        float3 lit = actor::highlighted(frost.albedo(color), highlight);
        // The override again, by the rim glow of the frosted normal.
        float3 nvFrostedUnit = normalize(nvFrosted);
        float glowFinal = actor::rimGlow(nvFrostedUnit, height);
        float roughWet = wet.smoothing(metalness) * blood.roughness(roughDetail);

        actor::Surface s;
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        C.finish(s, lit, over, glow, glowFinal,
                 ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                     blood.emissionScale(),
                 hit.emission(), highlight, px.viewDir, nvFrostedUnit, i);
        s.visible = fadeKept(i);
        s.alpha = D.alpha(albedoMap.w, actor::boundsAngle(px.objectPos), i);
        return s;
    }
};

/// `hero_opaque_alphatest_cloth_crystal`: the crystal with the cloth's sheen and a flow
/// map's anisotropy (its map read at the origin, as the plain cloth's).
public struct HeroClothCrystal<D : IHeroDissolve> : actor::IAnisoGraph
{
    public static float3 flow(Interpolants i)
    {
        float2 flowXy = toSigned(sampleMap(flowMap, HeroFlowNone.uv(i)).xy);
        return float3(flowXy, mat(AnisoFlowMapStrength));
    }

    public static actor::Surface evaluate(Interpolants i) { return HeroCrystal<D, HeroCrystalCloth>.evaluate(i); }
};
