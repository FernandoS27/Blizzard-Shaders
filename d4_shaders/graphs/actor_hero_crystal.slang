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

/// CBStatic 67 and 68: the sun's colour and its direction in view space; 62's w its
/// strength [inferred from the crystal's highlight; writer not traced].
float3 d4SunColor() { return gStatic[67].xyz; }
float3 d4SunDirection() { return gStatic[68].xyz; }
float d4SunStrength() { return gStatic[62].w; }

/// What the crystal does after its lit colour: the albedo and the emission, from the
/// override colour and the two rim glows (of the mapped and the frosted normal), the
/// blood-dimmed emissive term and the hit flash's.
public interface IHeroCrystalFinish
{
    /// Whether the material's sharpen applies to the emission mask.
    static bool sharpens();
    static void finish(inout D4ActorSurface s, float3 lit, float4 over, float glow, float glowFinal, float emissive,
                       float flashTerm, float3 highlight, float3 viewDir, float3 nvFrostedUnit, D4Interpolants i);
}

public struct HeroCrystalPlain : IHeroCrystalFinish
{
    public static bool sharpens() { return true; }
    public static void finish(inout D4ActorSurface s, float3 lit, float4 over, float glow, float glowFinal, float emissive,
                              float flashTerm, float3 highlight, float3 viewDir, float3 nvFrostedUnit, D4Interpolants i)
    {
        s.albedo = lerp(lit, over.xyz, over.w * glowFinal);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), (emissive + glow) + flashTerm) /
                         d4Exposure(tex151, exposureSampler) +
                     glowFinal;
    }
};

/// `_cloth_crystal`: no sharpen; the cloth's sheen where the cloth mask and the metal
/// leave it.
public struct HeroCrystalCloth : IHeroCrystalFinish
{
    public static bool sharpens() { return false; }
    public static void finish(inout D4ActorSurface s, float3 lit, float4 over, float glow, float glowFinal, float emissive,
                              float flashTerm, float3 highlight, float3 viewDir, float3 nvFrostedUnit, D4Interpolants i)
    {
        float3 overlaid = lerp(lit, over.xyz, over.w * glowFinal);
        float3 fuzzy = d4ClothFuzz(overlaid, viewDir, nvFrostedUnit, mat(FuzzyShadingEffect), mat(FuzzyShadingPower));
        s.albedo = lerp(fuzzy, overlaid, saturate((s.metal + 1.0) - d4Sample(tex108, i.texcoord8().xy).x));
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), (flashTerm + glow) + emissive) /
                         d4Exposure(tex151, exposureSampler) +
                     glowFinal;
    }
};

public struct HeroCrystal<D : IHeroDissolve, C : IHeroCrystalFinish> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = i.texcoord12(), uvB = i.texcoord13(), uvC = i.texcoord14(), uvD = i.texcoord15();
        float4 uvE = i.texcoord16(), uvF = i.texcoord17();
        float vertexMask = i.texcoord11().z;

        // The crystal normal, its map pushed along the view by the bump height, laid
        // over the base normal and cut to facets by the quantize value.
        float3 tanView = d4TangentView(-p, g, t);
        float invViewLen = rsqrt(dot(tanView, tanView));
        float bump = mat(BumpHeight) - 0.5;
        float2 uvBump = float2(uvB.x + ((tanView.x * 0.0500000007) * bump) * invViewLen,
                               uvB.y - ((bump * 0.0500000007) * tanView.y) * invViewLen);
        float2 crystalXy = d4Sample(tex49, uvBump).xy * 2.0 - 1.0;
        float2 baseXy = d4Sample(normal, uvC.xy).xy * 2.0 - 1.0;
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

        D4DetailSets sets = D4DetailSets(uvE.xy, uvC.zw, uvD.xy, uvD.zw);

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

        // The facets' highlight: where their normal meets the half vector to the sun,
        // weaker as the sun is; a bonus where the (inverted) facet fresnel is past its size.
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

        // Sparkles: 202 times the parallax layer, pushed by its depth along the view.
        float depth = (mat(Emissive3ParallaxDepth) - 0.5) * 0.0500000007;
        float2 uvSparkle = float2(uvF.z + (depth * tanView.x) * invViewLen, uvF.w - (depth * tanView.y) * invViewLen);
        float sparkle = ((d4Sample(tex202, uvF.xy).x * env) * d4Sample(tex203, uvSparkle).x) * mat(SparklingEmissiveMultiplier);

        // Albedo: lifted by the facet fresnel and toward the highlight's colour where
        // the bonus is, where the crystal mask is; then the dye.
        float4 albedoMap = d4Sample(albedo, uvB.zw);
        float3 lifted = saturate(albedoMap.xyz * facetFresnel + albedoMap.xyz);
        float3 highlightColor = mat(UseCustomColorForHighlight) > 0.5 ? mat(ReflectionHighlightColor).xyz : d4SunColor();
        float3 crystalColor = ((lifted - albedoMap.xyz) + (highlightColor - lifted) * saturate(bonus)) * crystalMask +
                              albedoMap.xyz;

        D4Dye dye = D4Dye(uv0.xy, sets.mask, crystalColor, d4Sample(roughness, uv0.xy).x);

        // Emission: the mask leaning to the highlight and the sparkles where the crystal
        // is (optionally sharpened), the fresnel-weighted map and the colour.
        float glowMask = ((env - emMask) + sparkle) * crystalMask + emMask;
        float sharpen = min(mat(EmissiveSharpenMiddleValue), mat(EmissiveSharpenWidth));
        float mask = C.sharpens() && mat(UseSharpen) > 0.5 ? saturate(((glowMask - mat(EmissiveSharpenMiddleValue)) + sharpen) / (sharpen * 2.0))
                                           : glowMask;
        float emMap = d4ActorEmissiveMap(uvE.zw, gDotV);
        float3 emColor = d4ActorEmissiveColor(obj, i.texcoord18().xy, D4_MATTEX_EMISSIVE);

        float roughDetail = sets.roughness(dye.roughness);
        float chrFresnel = ((d4Sample(worldDyeMask, uv0.xy).x * d4ActorFresnel(dot(v, normalize(nv)), twoSided, mat(FresnelPower),
                                                                               mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = lerp(dye.over(crystalColor), emColor,
                            mask * mat(EmissiveColorLerp) + emMap);
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);

        float flash = d4HitFlashFresnel(nv, g, vd);

        // Blood, then the override colour by the rim glow of the mapped normal.
        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float height = d4BoundsHeight(obj);
        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, mat(BloodColor).xyz, blood);
        color = lerp(color, over.xyz, over.w * glow);

        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        color = hit.over(color);

        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : d4Sample(metal, uvA.xy).x;
        float metalness = metalMap - metalMap * blood;
        float wet = d4ActorWetness();
        color = color * d4WetDarken(metalness, wet);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        float ao = d4Sample(ao, uvA.zw).x;
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0.xy);
        float3 nFrosted = d4FrostNormal(n, frost, obj);
        float3 nvFrosted = mul(nFrosted, tbn);
        float3 highlight = d4ActorHighlight(gDotV);
        float3 lit = d4Highlighted(d4Frosted(color, frost), highlight);
        // The override again, by the rim glow of the frosted normal.
        float3 nvFrostedUnit = normalize(nvFrosted);
        float glowFinal = d4ActorRimGlow(nvFrostedUnit, height);
        float roughWet = d4WetRoughness(metalness, wet) * d4BloodiedRoughness(roughDetail, blood);

        D4ActorSurface s;
        s.roughness = d4FrostedRoughness(roughWet, frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        C.finish(s, lit, over, glow, glowFinal,
                 ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                     d4BloodEmissionScale(blood),
                 hit.emission(), highlight, vd, nvFrostedUnit, i);
        s.visible = d4FadeKept(i);
        s.alpha = D.alpha(albedoMap.w, d4BoundsAngle(obj), i);
        return s;
    }
};

/// `hero_opaque_alphatest_cloth_crystal`: the crystal with the cloth's sheen and a flow
/// map's anisotropy (its map read at the origin, as the plain cloth's).
public struct HeroClothCrystal<D : IHeroDissolve> : ID4ActorAnisoGraph
{
    public static float3 flow(D4Interpolants i)
    {
        float2 flowXy = d4Sample(tex88, HeroFlowNone.uv(i)).xy * 2.0 - 1.0;
        return float3(flowXy, mat(AnisoFlowMapStrength));
    }

    public static D4ActorSurface evaluate(D4Interpolants i) { return HeroCrystal<D, HeroCrystalCloth>.evaluate(i); }
};
