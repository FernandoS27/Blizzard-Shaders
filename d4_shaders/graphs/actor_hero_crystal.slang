// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' crystal (`hero_opaque_crystal` and its alpha test): a faceted crystal
// normal over the base one where the crystal mask is, a highlight where the facets
// face the sun, sparkles behind a parallax layer, and the hero's dyes, detail
// normals, frost, blood and hit flash; and `hero_opaque_alphatest_cloth_crystal`,
// the same with the cloth's sheen and anisotropy.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

// The sparkles' parallax layer (203); the sparkles themselves are 202's.
#ifdef D4_VK_BINDINGS
#define D4_CRYSTAL_ROLE(id) \
    [[vk::binding(D4_VK_T_tex##id, 1)]] Texture2D<float4> tex##id : register(D4_T_tex##id);
#else
#define D4_CRYSTAL_ROLE(id) \
    Texture2D<float4> tex##id : register(D4_T_tex##id);
#endif
#ifndef D4_T_tex203
#define D4_T_tex203 t0
#endif
D4_CRYSTAL_ROLE(203)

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
    public static void finish(inout actor::Surface s, float3 lit, float4 over, float glow, float glowFinal, float emissive,
                              float flashTerm, float3 highlight, float3 viewDir, float3 nvFrostedUnit, Interpolants i)
    {
        s.albedo = lerp(lit, over.xyz, over.w * glowFinal);
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), (emissive + glow) + flashTerm) /
                         readExposure(tex151, exposureSampler) +
                     glowFinal;
    }
};

/// `_cloth_crystal`: no sharpen; the cloth's sheen where the cloth mask and the metal
/// leave it.
public struct HeroCrystalCloth : IHeroCrystalFinish
{
    public static bool sharpens() { return false; }
    public static void finish(inout actor::Surface s, float3 lit, float4 over, float glow, float glowFinal, float emissive,
                              float flashTerm, float3 highlight, float3 viewDir, float3 nvFrostedUnit, Interpolants i)
    {
        float3 overlaid = lerp(lit, over.xyz, over.w * glowFinal);
        float3 fuzzy = actor::clothFuzz(overlaid, viewDir, nvFrostedUnit, mat(FuzzyShadingEffect), mat(FuzzyShadingPower));
        s.albedo = lerp(fuzzy, overlaid, saturate((s.metal + 1.0) - sampleMap(tex108, i.texcoord8().xy).x));
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), (flashTerm + glow) + emissive) /
                         readExposure(tex151, exposureSampler) +
                     glowFinal;
    }
};

public struct HeroCrystal<D : IHeroDissolve, C : IHeroCrystalFinish> : actor::IGraph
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
        float invViewLen = rsqrt(dot(tanView, tanView));
        float bump = mat(BumpHeight) - 0.5;
        float2 uvBump = float2(uvB.x + ((tanView.x * 0.0500000007) * bump) * invViewLen,
                               uvB.y - ((bump * 0.0500000007) * tanView.y) * invViewLen);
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

        // The facets' highlight: where their normal meets the half vector to the sun,
        // weaker as the sun is; a bonus where the (inverted) facet fresnel is past its size.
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
        float2 uvSparkle = float2(uvF.z + (depth * tanView.x) * invViewLen, uvF.w - (depth * tanView.y) * invViewLen);
        float sparkle = ((sampleMap(tex202, uvF.xy).x * env) * sampleMap(tex203, uvSparkle).x) * mat(SparklingEmissiveMultiplier);

        // Albedo: lifted by the facet fresnel and toward the highlight's colour where
        // the bonus is, where the crystal mask is; then the dye.
        float4 albedoMap = sampleMap(albedo, uvB.zw);
        float3 lifted = saturate(albedoMap.xyz * facetFresnel + albedoMap.xyz);
        float3 highlightColor = mat(UseCustomColorForHighlight) > 0.5 ? mat(ReflectionHighlightColor).xyz : scene::sunColor();
        float3 crystalColor = ((lifted - albedoMap.xyz) + (highlightColor - lifted) * saturate(bonus)) * crystalMask +
                              albedoMap.xyz;

        actor::Dye dye = actor::Dye(uv0.xy, sets.mask, crystalColor, sampleMap(roughness, uv0.xy).x);

        // Emission: the mask leaning to the highlight and the sparkles where the crystal
        // is (optionally sharpened), the fresnel-weighted map and the colour.
        float glowMask = ((env - emMask) + sparkle) * crystalMask + emMask;
        float sharpen = min(mat(EmissiveSharpenMiddleValue), mat(EmissiveSharpenWidth));
        float mask = C.sharpens() && mat(UseSharpen) > 0.5 ? saturate(((glowMask - mat(EmissiveSharpenMiddleValue)) + sharpen) / (sharpen * 2.0))
                                           : glowMask;
        float emMap = actor::emissiveMap(uvE.zw, gDotV);
        float3 emColor = actor::emissiveColor(objectPos, i.texcoord18().xy, D4_MATTEX_EMISSIVE);

        float roughDetail = sets.roughness(dye.roughness);
        float chrFresnel = ((sampleMap(worldDyeMask, uv0.xy).x *
                             actor::fresnel(dot(viewVec, normalize(viewNormal)), twoSided, mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = lerp(dye.over(crystalColor), emColor,
                            mask * mat(EmissiveColorLerp) + emMap);
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // Blood, then the override colour by the rim glow of the mapped normal.
        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        float height = actor::boundsHeight(objectPos);
        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();
        color = blood.albedo(color);
        color = lerp(color, over.xyz, over.w * glow);

        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        color = hit.over(color);

        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : sampleMap(metal, uvA.xy).x;
        float metalness = metalMap - metalMap * blood.cover;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = color * wet.darkening(metalness);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        float ao = sampleMap(ao, uvA.zw).x;
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0.xy));
        float3 nFrosted = frost.normal(n, objectPos);
        float3 nvFrosted = mul(nFrosted, tbn);
        float3 highlight = actor::highlight(gDotV);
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
                 hit.emission(), highlight, viewDir, nvFrostedUnit, i);
        s.visible = fadeKept(i);
        s.alpha = D.alpha(albedoMap.w, actor::boundsAngle(objectPos), i);
        return s;
    }
};

/// `hero_opaque_alphatest_cloth_crystal`: the crystal with the cloth's sheen and a flow
/// map's anisotropy (its map read at the origin, as the plain cloth's).
public struct HeroClothCrystal<D : IHeroDissolve> : actor::IAnisoGraph
{
    public static float3 flow(Interpolants i)
    {
        float2 flowXy = sampleMap(tex88, HeroFlowNone.uv(i)).xy * 2.0 - 1.0;
        return float3(flowXy, mat(AnisoFlowMapStrength));
    }

    public static actor::Surface evaluate(Interpolants i) { return HeroCrystal<D, HeroCrystalCloth>.evaluate(i); }
};
