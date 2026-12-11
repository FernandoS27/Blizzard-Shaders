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

/// The view direction in tangent space, unnormalised, as the bump and parallax
/// offsets read it (the bitangent's x term reassociated, as the game's compiler did).
float3 crystalTangentView(float3 v, float3 g, float4 t)
{
    float3 cr = cross(g, t.xyz);
    return float3(mad(t.z, v.z, mad(t.y, v.y, t.x * v.x)),
                  mad(cr.z * t.w, v.z, mad(cr.y * t.w, v.y, (t.w * v.x) * cr.x)),
                  mad(g.z, v.z, mad(g.y, v.y, g.x * v.x)));
}

/// What the crystal does after its lit colour: the albedo and the emission, from the
/// override colour and the two rim glows (of the mapped and the frosted normal), the
/// blood-dimmed emissive term and the hit flash's.
public interface IHeroCrystalFinish
{
    /// Whether the material's sharpen applies to the emission mask.
    static bool sharpens();
    static void finish(inout D4ActorSurface s, float3 lit, float4 over, float glow, float glowFinal, float emissive,
                       float flashTerm, float3 highlight, float3 vd, float3 nfin, D4Interpolants i);
}

public struct HeroCrystalPlain : IHeroCrystalFinish
{
    public static bool sharpens() { return true; }
    public static void finish(inout D4ActorSurface s, float3 lit, float4 over, float glow, float glowFinal, float emissive,
                              float flashTerm, float3 highlight, float3 vd, float3 nfin, D4Interpolants i)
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
                              float flashTerm, float3 highlight, float3 vd, float3 nfin, D4Interpolants i)
    {
        float3 overlaid = lerp(lit, over.xyz, over.w * glowFinal);
        float3 fuzzy = d4ClothFuzz(overlaid, vd, nfin, mat(FuzzyShadingEffect), mat(FuzzyShadingPower));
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
        float3 tv = crystalTangentView(-p, g, t);
        float rv = rsqrt(dot(tv, tv));
        float bump = mat(BumpHeight) - 0.5;
        float2 uvBump = float2(uvB.x + ((tv.x * 0.0500000007) * bump) * rv, uvB.y - ((bump * 0.0500000007) * tv.y) * rv);
        float2 nx = d4Sample(tex49, uvBump).xy * 2.0 - 1.0;
        float2 nb = d4Sample(normal, uvC.xy).xy * 2.0 - 1.0;
        float zx = sqrt(max(1.0 - nx.x * nx.x - nx.y * nx.y, 0.0));
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float k = mat(CrystalNormalIntensity);
        float3 sum = float3(nb.x + nx.x * k, nb.y + nx.y * k, ((zx - 1.0) * k + 1.0) + zb);
        float3 crystal = rsqrt(dot(sum, sum)) * sum;
        float3 facet = floor(crystal * mat(QuantizeValue)) / max(mat(QuantizeValue), 0.00999999978);

        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;
        float emMask = d4Sample(tex86, uvEm).x;
        float crystalMask = saturate(emMask + mat(CrystalMaskBias));

        // Which of three detail sets the dye mask's channel takes (CBAppearance 14..15).
        uint set = uint(d4DetailSetOfChannel(d4DyeChannel(d4Sample(tex54, uvE.xy).x)));
        float d1 = set == 1u ? 1.0 : 0.0, d2 = set == 2u ? 1.0 : 0.0, d3 = set == 3u ? 1.0 : 0.0;

        // Normal: the crystal over the base where the mask is, then each detail set's.
        float3 nbase = lerp(float3(nb, zb), crystal, crystalMask);
        float2 n1 = d4Sample(tex212, uvC.zw).xy * 2.0 - 1.0;
        float2 n2 = d4Sample(tex213, uvD.xy).xy * 2.0 - 1.0;
        float2 n3 = d4Sample(tex214, uvD.zw).xy * 2.0 - 1.0;
        float z1 = (sqrt(max(1.0 - n1.x * n1.x - n1.y * n1.y, 0.0)) - 1.0) * d1 + 1.0;
        float z2 = (sqrt(max(1.0 - n2.x * n2.x - n2.y * n2.y, 0.0)) - 1.0) * d2 + 1.0;
        float z3 = (sqrt(max(1.0 - n3.x * n3.x - n3.y * n3.y, 0.0)) - 1.0) * d3 + 1.0;
        float k1 = d1 * mat(NormalIntensityDetailMap1);
        float3 a = float3(nbase.x * z1 + k1 * n1.x * nbase.z, nbase.y * z1 + k1 * n1.y * nbase.z, nbase.z * z1);
        float ra = rsqrt(dot(a, a));
        float za = ra * a.z;
        float k2 = d2 * mat(NormalIntensityDetailMap2);
        float3 b = float3((a.x * z2) * ra + k2 * n2.x * za, (a.y * z2) * ra + k2 * n2.y * za, za * z2);
        float rb = rsqrt(dot(b, b));
        float zb2 = rb * b.z;
        float k3 = mat(NormalIntensityDetailMap3) * d3;
        float3 c = float3((b.x * z3) * rb + k3 * n3.x * zb2, (b.y * z3) * rb + k3 * n3.y * zb2, zb2 * z3);
        float3 n = rsqrt(dot(c, c)) * c;

        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nq = mul(facet, tbn);
        float3 nv = mul(n, tbn);
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float twoSided = mat(FresnelDoubleSided);
        float facetFresnel = d4ActorFresnel(dot(v, normalize(nq)), twoSided, mat(FresnelPower), mat(FresnelSlope));
        float gDotV = dot(v, normalize(g));

        // The facets' highlight: where their normal meets the half vector to the sun,
        // weaker as the sun is; a bonus where the (inverted) facet fresnel is past its size.
        float facing = dot(normalize(d4SunDirection() + vd), facet);
        float sun = saturate(d4SunStrength() * 0.5 - 1.0);
        float sunFade = (sun * sun * (3.0 - sun * 2.0) - 1.0) * mat(EnvHighlightAlphaSunInfluence) + 1.0;
        float inverse = saturate(ceil(mat(FresnelInverse)));
        float bonusFresnel = inverse * (facetFresnel * -2.0 + 1.0) + facetFresnel;
        float bonus = bonusFresnel < mat(EnvBonusFresnelSize) ? 0.0 : 1.0;
        float env = ((mat(EnvEmissiveInner) + (mat(EnvHighlightMultiplier) * (facing < mat(EnvHighlightSize) ? 0.0 : 1.0)) *
                                                  sunFade) +
                     (mat(EnvEmissiveOuter) - mat(EnvEmissiveInner)) * facetFresnel) +
                    mat(EnvBonusFresnelMult) * bonus;

        // Sparkles: 202 times the parallax layer, pushed by its depth along the view.
        float depth = (mat(Emissive3ParallaxDepth) - 0.5) * 0.0500000007;
        float2 uvSparkle = float2(uvF.z + (depth * tv.x) * rv, uvF.w - (depth * tv.y) * rv);
        float sparkle = ((d4Sample(tex202, uvF.xy).x * env) * d4Sample(tex203, uvSparkle).x) * mat(SparklingEmissiveMultiplier);

        // Albedo: lifted by the facet fresnel and toward the highlight's colour where
        // the bonus is, where the crystal mask is; then the dye.
        float4 albedoMap = d4Sample(albedo, uvB.zw);
        float3 lifted = saturate(albedoMap.xyz * facetFresnel + albedoMap.xyz);
        float3 highlightColor = mat(UseCustomColorForHighlight) > 0.5 ? mat(ReflectionHighlightColor).xyz : d4SunColor();
        float3 crystalColor = ((lifted - albedoMap.xyz) + (highlightColor - lifted) * saturate(bonus)) * crystalMask +
                              albedoMap.xyz;

        float4 dyeTex = d4Sample(tex56, uv0.xy);
        float lo = (dyeTex.x - mat(DyeRampLevelsMin)) * 0.5 / (mat(DyeRampLevelsMid) - mat(DyeRampLevelsMin));
        float hi = (dyeTex.x - mat(DyeRampLevelsMid)) * 0.5 / (mat(DyeRampLevelsMax) - mat(DyeRampLevelsMid)) + 0.5;
        float ramp = lerp(lo, hi, dyeTex.x);
        float rough = d4Sample(roughness, uv0.xy).x;
        float3 dyed = crystalColor;
        float dyedRough = rough;
        uint channel = (d4Sample(tex54, uvE.xy).x <= 0.0 || !d4DyesOn()) ? 0u
                                                                           : (uint(d4Sample(tex54, uvE.xy).x * 255.0) >> 5) + 1u;
        if (channel != 0u)
        {
            uint dye = channel - 1u;
            uint row = dye * 3u;
            float t2 = ramp * 2.0;
            if (ramp > 0.5)
                dyed = lerp(d4DyeRamp(row + 1u).xyz, d4DyeRamp(row + 2u).xyz, t2 - 1.0);
            else
                dyed = lerp(d4DyeRamp(row).xyz, d4DyeRamp(row + 1u).xyz, t2);
            dyedRough = saturate(d4DyeRoughness(dye) + rough);
        }

        // Emission: the mask leaning to the highlight and the sparkles where the crystal
        // is (optionally sharpened), the fresnel-weighted map and the colour.
        float glowMask = ((env - emMask) + sparkle) * crystalMask + emMask;
        float sharpen = min(mat(EmissiveSharpenMiddleValue), mat(EmissiveSharpenWidth));
        float mask = C.sharpens() && mat(UseSharpen) > 0.5 ? saturate(((glowMask - mat(EmissiveSharpenMiddleValue)) + sharpen) / (sharpen * 2.0))
                                           : glowMask;
        float emFresnel = d4ActorFresnel(gDotV, twoSided, mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, uvE.zw).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))
                                                            : i.texcoord18().xy;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        float roughDetail = saturate((((d4Sample(tex218, uvC.zw).x * 2.0 - 1.0) * d1) * mat(RoughnessIntensityDetailMap1) +
                                      ((d4Sample(tex219, uvD.xy).x * 2.0 - 1.0) * d2) * mat(RoughnessIntensityDetailMap2)) +
                                     ((d4Sample(tex220, uvD.zw).x * 2.0 - 1.0) * d3) * mat(RoughnessIntensityDetailMap3) +
                                     dyedRough);
        float chrFresnel = ((d4Sample(worldDyeMask, uv0.xy).x * d4ActorFresnel(dot(v, normalize(nv)), twoSided, mat(FresnelPower),
                                                                               mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = lerp(lerp(crystalColor, dyed, mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.y : 1.0), emColor,
                            mask * mat(EmissiveColorLerp) + emMap);
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);

        // The hit flash's fresnel, the mapped normal leaning the geometric one by the influence.
        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

        // Blood, then the override colour by the rim glow of the mapped normal.
        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float height = d4BoundsHeight(obj);
        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, mat(BloodColor).xyz, blood);
        color = lerp(color, over.xyz, over.w * glow);

        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        color = proximity * ((tinted - color) + (flashColor - tinted) * saturate(flashBoosted)) + color;

        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.z : d4Sample(metal, uvA.xy).x;
        float metalness = metalMap - metalMap * blood;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        color = color * ((saturate(0.800000012 - metalness * 0.24000001) * -0.649999976) * wet + 1.0);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        float ao = d4Sample(ao, uvA.zw).x;
        float frostLow = saturate((vertexMask - 0.100000001) * 2.0);
        float frostHigh = exp2(log2(saturate((saturate(vertexMask) - 0.349999994) * 2.0)) * 5.0);
        float frostFine = frostLow * d4Sample(tex46, obj.xy * 1.25).x;
        float frostCoarse = d4Sample(tex46, obj.xy * 2.5).x *
                            saturate(saturate(1.0 - exp2(log2(ao) * 15.0)) * frostHigh + frostHigh);
        float frostBase = d4Sample(tex46, mad(uv0.xy, 2.0, d4FrostScroll())).x;
        float frost = d4ActorSurfaceState().y *
                      saturate(frostBase * (frostCoarse + frostLow * 0.699999988 * (frostFine * frostFine)) *
                               saturate(exp2(log2(d4BoundsAt(obj, 2) * 1.25) * 10.0)));
        float2 ice = d4Sample(tex49, obj.xy * 3.0).xy;
        float2 iceN = ice * 2.0 - 1.0;
        float3 nf = float3(frost * ((-0.200000003 - n.x) + ice.x * 0.400000006) + n.x,
                           frost * ((-0.200000003 - n.y) + ice.y * 0.400000006) + n.y,
                           frost * ((1.0 - n.z) + (sqrt(max(1.0 - iceN.x * iceN.x - iceN.y * iceN.y, 0.0)) - 1.0) * 0.200000003) + n.z);
        float3 nvf = mul(nf, tbn);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));
        float3 lit = mad(0.25, highlight, lerp(color, float3(0.267358005, 0.363604009, 0.388909996), frost));
        // The override again, by the rim glow of the frosted normal.
        float3 nfin = normalize(nvf);
        float glowFinal = d4ActorRimGlow(nfin, height);
        float roughWet = (wet * (metalness * 0.0840000138 - 0.280000031) + 1.0) * lerp(roughDetail, 0.100000001, blood);
        float metalSat = saturate(metalness * 1.20000005);

        D4ActorSurface s;
        s.roughness = lerp(roughWet, 0.800000012, frost);
        s.metal = metalSat - metalSat * frost;
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvf;
        C.finish(s, lit, over, glow, glowFinal,
                 ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                     (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017),
                 proximity * flashBoosted, highlight, vd, nfin, i);
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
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
        float2 f = d4Sample(tex88, HeroFlowNone.uv(i)).xy * 2.0 - 1.0;
        return float3(f, mat(AnisoFlowMapStrength));
    }

    public static D4ActorSurface evaluate(D4Interpolants i) { return HeroCrystal<D, HeroCrystalCloth>.evaluate(i); }
};
