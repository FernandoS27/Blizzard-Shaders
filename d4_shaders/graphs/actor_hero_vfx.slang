// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' VFX layer (`hero_opaque_vfxLayer_vertAnim_noise_directional`): the
// standard hero surface, its emission and fresnel lift replaced by an effect laid
// over it, two scrolling noises through a colour gradient or map, masked by a
// shape and distorted.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

// The layer's two noises (197, 198).
#ifdef D4_VK_BINDINGS
#define D4_HERO_VFX_ROLE(id) \
    [[vk::binding(D4_VK_T_tex##id, 1)]] Texture2D<float4> tex##id : register(D4_T_tex##id);
#else
#define D4_HERO_VFX_ROLE(id) \
    Texture2D<float4> tex##id : register(D4_T_tex##id);
#endif
#ifndef D4_T_tex197
#define D4_T_tex197 t0
#endif
#ifndef D4_T_tex198
#define D4_T_tex198 t0
#endif
D4_HERO_VFX_ROLE(197)
D4_HERO_VFX_ROLE(198)

// The CBMatTex rows of the layer's transforms: its noises (197, 198), distortion (105),
// emissive map (202), colour map (90) and shape (93).
#ifndef D4_MATTEX_VFX_NOISE1
#define D4_MATTEX_VFX_NOISE1 0
#endif
#ifndef D4_MATTEX_VFX_NOISE2
#define D4_MATTEX_VFX_NOISE2 0
#endif
#ifndef D4_MATTEX_VFX_DISTORTION
#define D4_MATTEX_VFX_DISTORTION 0
#endif
#ifndef D4_MATTEX_VFX_EMISSIVE
#define D4_MATTEX_VFX_EMISSIVE 0
#endif
#ifndef D4_MATTEX_VFX_COLOR
#define D4_MATTEX_VFX_COLOR 0
#endif
#ifndef D4_MATTEX_VFX_SHAPE
#define D4_MATTEX_VFX_SHAPE 0
#endif

/// A layer map's UV by its type: 1 around the bounds, 2 the second set, else the first.
float2 heroVfxUv(float type, float4 uv0, float4 obj)
{
    return type == 2.0 ? uv0.zw : (type == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2)) : uv0.xy);
}

/// A UV through CBMatTex row @p row's transform, the distortion's offset added to its
/// translation.
float2 heroVfxMove(uint row, float2 uv, float2 offset)
{
    return float2((gMatTex[row].w + offset.x) + mad(gMatTex[row].y, uv.y, gMatTex[row].x * uv.x),
                  (gMatTex[row + 1].w + offset.y) + mad(gMatTex[row + 1].y, uv.y, gMatTex[row + 1].x * uv.x));
}

/// The layer laid over a surface: a distortion, two noises through a colour gradient or map,
/// masked by a shape. The shape and the gradient read through the druid dissolve's sampler,
/// the rest through the noise's.
public struct HeroVfxLayerNode
{
    public float2 offset, uvGlobal;
    public float noise1, noise2, mask, colorWeight, emWeight, emNoise;
    public float3 color;

    public static HeroVfxLayerNode make(float4 uv0, float4 obj)
    {
        HeroVfxLayerNode l;
        float2 d = d4SampleWith(tex105, uvNoiseSampler, d4MatTexTransform(D4_MATTEX_VFX_DISTORTION,
                                                                          heroVfxUv(mat(ChrGlobalUVType), uv0, obj))).xy * 2.0 - 1.0;
        l.offset = float2((mat(UVDistortion1UStrength) * d.x) * mat(UVDistortionGlobalStrength),
                          (mat(UVDistortion1VStrength) * d.y) * mat(UVDistortionGlobalStrength));
        float2 uvNoise = heroVfxUv(mat(ChrNoiseUVType), uv0, obj);
        l.noise2 = d4SampleWith(tex198, uvNoiseSampler,
                                heroVfxMove(D4_MATTEX_VFX_NOISE2, uvNoise, mat(UVDistortionNoise2Strength) * l.offset)).x;
        l.noise1 = d4SampleWith(tex197, uvNoiseSampler,
                                heroVfxMove(D4_MATTEX_VFX_NOISE1, uvNoise, mat(UVDistortionNoise1Strength) * l.offset)).x;
        float2 uvShape = heroVfxUv(mat(ChrShapeMaskUVType), uv0, obj) + mat(UVDistortionShapeStrength) * l.offset;
        float shape = tex93.SampleBias(dissolveSampler, d4MatTexTransform(D4_MATTEX_VFX_SHAPE, uvShape), gStatic[107].w - 2.0).x +
                      mat(MaskAdd);
        float mask = saturate((shape / ((1.0 / mat(MaskBias) - 2.0) * (1.0 - shape) + 1.0)) * mat(MaskStrength));
        l.mask = mask;
        float gradientU = saturate(mat(ColorGradientUScalar) *
                                   (saturate((max(mat(Noise1ColorGradientMultiply) * l.noise1, l.noise2 * mat(Noise2ColorGradientMultiply)) - 0.5) *
                                                 (mat(ColorAlphaContrast) + 1.0) +
                                             0.5) +
                                    mat(ColorGradientUAdd)));
        l.uvGlobal = heroVfxUv(mat(ChrGlobalUVType), uv0, obj);
        float3 layerMap = d4SampleWith(tex90, uvNoiseSampler,
                                       heroVfxMove(D4_MATTEX_VFX_COLOR, l.uvGlobal, mat(UVDistortionColorStrength) * l.offset)).xyz;
        float3 layerGradient = d4SampleWith(tex90, dissolveSampler, float2(gradientU, mat(ColorGradientV))).xyz;
        l.color = mat(ChrColorMethod) == 2.0 ? layerGradient : layerMap;
        float lc = mat(ChrVfxLayerColorLerp);
        l.colorWeight = ((mask - (lc * 2.0) * mask) + (1.0 - mask) * mad(lc, 2.0, -1.0)) * lc + (lc * 2.0) * mask;

        // The emission's weight and noise.
        float le = mat(ChrVfxLayerEmissiveLerp);
        l.emWeight = le * (((mask - (mask * 2.0) * le) + mad(le, 2.0, -1.0) * (1.0 - mask)) + mask * 2.0);
        l.emNoise = saturate((max(mat(Noise1EmissiveMultiply) * l.noise1, mat(Noise2EmissiveMultiply) * l.noise2) - 0.5) *
                                 (mat(EmissiveAlphaContrast) + 1.0) +
                             0.5);
        return l;
    }

    /// The emissive map (202) at the distorted UV.
    public float emissiveMap()
    {
        return d4Sample(tex202, heroVfxMove(D4_MATTEX_VFX_EMISSIVE, uvGlobal, mat(UVDistortionEmissiveStrength) * offset)).x;
    }
};

/// What the layer's alpha test compares: the albedo's alpha, or the layer's shape and noises.
/// `layerUnderDye`: the layer's colour lies on the albedo under the dye, not over it (its
/// detail normal and roughness then sum in another order too).
public interface IHeroVfxAlpha
{
    static float alpha(float albedoAlpha, float mask, float emNoise, float noise1, float noise2, D4Interpolants i);
    static bool layerUnderDye();
}

/// The noises' alpha, lifted to white and contrasted, leaning to the emission's by
/// the fresnel influence.
float d4HeroVfxNoiseAlpha(float emNoise, float noise1, float noise2)
{
    float a1 = mat(Noise1AlphaMultiply) * noise1, a2 = mat(Noise2AlphaMultiply) * noise2;
    float white = max(mat(Noise1AlphaLerpToWhite) * (1.0 - a1) + a1, mat(Noise2AlphaLerpToWhite) * (1.0 - a2) + a2);
    float noise = saturate((white - 0.5) * (mat(AlphaContrast) + 1.0) + 0.5);
    return (emNoise - noise) * mat(FresnelAlphaInfluence) + noise;
}

/// The albedo's alpha, times the noises' under the shape, through a hero dissolve.
public struct HeroVfxAlphaOf<D : IHeroDissolve> : IHeroVfxAlpha
{
    public static float alpha(float albedoAlpha, float mask, float emNoise, float noise1, float noise2, D4Interpolants i)
    {
        float layer = d4HeroVfxNoiseAlpha(emNoise, noise1, noise2) * albedoAlpha;
        return D.alpha((layer - albedoAlpha) * mask + albedoAlpha, d4BoundsAngle(i.texcoord7()), i);
    }
    public static bool layerUnderDye() { return false; }
};

/// `_ditherBlur`: the noises' alpha over the albedo's under the shape; every other
/// pixel, in a checker.
public struct HeroVfxAlphaDitherBlur : IHeroVfxAlpha
{
    public static float alpha(float albedoAlpha, float mask, float emNoise, float noise1, float noise2, D4Interpolants i)
    {
        float layer = d4HeroVfxNoiseAlpha(emNoise, noise1, noise2);
        float base = mat(ChrVfxLayerAlphaLerp) * (albedoAlpha - 1.0) + 1.0;
        return ((layer - base) * mask + base) * MountOpacityChecker.alpha(albedoAlpha, i);
    }
    public static bool layerUnderDye() { return true; }
};

public struct HeroVfxLayer<D : IHeroDissolve> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i) { return HeroVfxLayerWith<HeroVfxAlphaOf<D>>.evaluate(i); }
};

/// Metal and albedo in TEXCOORD12, the normal in 13's xy, AO in 16's zw; detail sets 1
/// and 2 in 17, the dye mask and set 3 in 18.
public struct HeroVfxLayerWith<A : IHeroVfxAlpha> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = i.texcoord12(), uvC = i.texcoord17(), uvD = float4(i.texcoord18().zw, i.texcoord18().xy);
        float2 uvNormal = i.texcoord13().xy, uvAo = i.texcoord16().zw;
        float vertexMask = i.texcoord11().z;

        // Which of three detail sets the dye mask's channel takes (CBAppearance 14..15).
        uint set = uint(d4DetailSetOfChannel(d4DyeChannel(d4Sample(tex54, uvD.zw).x)));
        float d1 = set == 1u ? 1.0 : 0.0, d2 = set == 2u ? 1.0 : 0.0, d3 = set == 3u ? 1.0 : 0.0;

        // Normal: the base map, then each detail set's map laid over it.
        float2 n1 = d4Sample(tex212, uvC.xy).xy * 2.0 - 1.0;
        float2 n2 = d4Sample(tex213, uvC.zw).xy * 2.0 - 1.0;
        float2 n3 = d4Sample(tex214, uvD.xy).xy * 2.0 - 1.0;
        float2 nb = d4Sample(normal, uvNormal).xy * 2.0 - 1.0;
        float z1 = (sqrt(max(1.0 - n1.x * n1.x - n1.y * n1.y, 0.0)) - 1.0) * d1 + 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float z2 = (sqrt(max(1.0 - n2.x * n2.x - n2.y * n2.y, 0.0)) - 1.0) * d2 + 1.0;
        float k1 = d1 * mat(NormalIntensityDetailMap1);
        float3 a = float3(nb.x * z1 + k1 * n1.x * zb, nb.y * z1 + k1 * n1.y * zb, zb * z1);
        float ra = rsqrt(dot(a, a));
        float za = ra * a.z;
        float z3 = (sqrt(max(1.0 - n3.x * n3.x - n3.y * n3.y, 0.0)) - 1.0) * d3 + 1.0;
        float k2 = d2 * mat(NormalIntensityDetailMap2);
        float3 b = A.layerUnderDye() ? float3((a.x * z2) * ra + k2 * n2.x * za, (a.y * z2) * ra + k2 * n2.y * za, za * z2)
                                     : float3((ra * z2) * a.x + k2 * n2.x * za, (ra * z2) * a.y + k2 * n2.y * za, za * z2);
        float rb = rsqrt(dot(b, b));
        float zb2 = rb * b.z;
        float k3 = mat(NormalIntensityDetailMap3) * d3;
        float3 c = float3(b.x * z3 * rb + k3 * n3.x * zb2, b.y * z3 * rb + k3 * n3.y * zb2, zb2 * z3);
        float3 n = rsqrt(dot(c, c)) * c;

        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uvAo).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        // The hit flash's fresnel, the mapped normal leaning the geometric one by the influence.
        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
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

        HeroVfxLayerNode l = HeroVfxLayerNode.make(uv0, obj);
        float mask = l.mask, noise1 = l.noise1, noise2 = l.noise2;
        float3 layerColor = l.color;
        float colorWeight = l.colorWeight;

        // The dye: a ramp coordinate from the dye texture by the material's levels,
        // the channel's ramp of three colours and its roughness offset.
        float4 dyeTex = d4Sample(tex56, uv0.xy);
        float lo = (dyeTex.x - mat(DyeRampLevelsMin)) * 0.5 / (mat(DyeRampLevelsMid) - mat(DyeRampLevelsMin));
        float hi = (dyeTex.x - mat(DyeRampLevelsMid)) * 0.5 / (mat(DyeRampLevelsMax) - mat(DyeRampLevelsMid)) + 0.5;
        float ramp = lerp(lo, hi, dyeTex.x);
        float rough = d4Sample(roughness, uv0.xy).x;
        float3 albedoMap = d4Sample(albedo, uvA.zw).xyz;
        float3 under = A.layerUnderDye() ? lerp(albedoMap, layerColor, colorWeight) : albedoMap;
        float3 dyed = under;
        float dyedRough = rough;
        uint channel = (d4Sample(tex54, uvD.zw).x <= 0.0 || !d4DyesOn()) ? 0u
                                                                           : (uint(d4Sample(tex54, uvD.zw).x * 255.0) >> 5) + 1u;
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

        // Emission: the layer's noise through its map, over the emissive mask.
        float emWeight = l.emWeight, emNoise = l.emNoise;
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;
        float layerEm = (mat(ChrVfxLayerEmissiveMultiplier) * emNoise) * l.emissiveMap();
        float em = lerp(d4Sample(tex86, uvEm).x * mat(ChrVfxLayerEmissiveTextureMultiplier), layerEm, emWeight);

        float r1 = ((d4Sample(tex218, uvC.xy).x * 2.0 - 1.0) * d1) * mat(RoughnessIntensityDetailMap1);
        float r2 = ((d4Sample(tex219, uvC.zw).x * 2.0 - 1.0) * d2) * mat(RoughnessIntensityDetailMap2);
        float r3 = ((d4Sample(tex220, uvD.xy).x * 2.0 - 1.0) * d3) * mat(RoughnessIntensityDetailMap3);
        float roughDetail = saturate((A.layerUnderDye() ? (r1 + r2) + dyedRough : (r2 + dyedRough) + r1) + r3);
        float3 nf = float3(frost * ((-0.200000003 - n.x) + ice.x * 0.400000006) + n.x,
                           frost * ((-0.200000003 - n.y) + ice.y * 0.400000006) + n.y,
                           frost * ((1.0 - n.z) + (sqrt(max(1.0 - iceN.x * iceN.x - iceN.y * iceN.y, 0.0)) - 1.0) * 0.200000003) + n.z);
        float3 base = lerp(under, dyed, mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.y : 1.0);
        float3 nvf = mul(nf, tbn);
        float3 color = A.layerUnderDye() ? base : lerp(base, layerColor, colorWeight);
        float3 nfin = normalize(nvf);
        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float tintFresnel = d4HitFlashByMode(d4HitFlashTintShape().y, flash);
        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.z : d4Sample(metal, uvA.xy).x;
        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float metalness = metalMap - metalMap * blood;
        float tintWeight = exp2(log2(saturate(tintFresnel)) * hf.y);
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float height = d4BoundsHeight(obj);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float flashMix = saturate(flashBoosted);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        float highlightFresnel = exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));
        float wetDarken = (saturate(0.800000012 - metalness * 0.24000001) * -0.649999976) * wet + 1.0;
        float3 highlight = d4HighlightColor() * highlightFresnel;
        color = (proximity * ((tinted - color) + (flashColor - tinted) * flashMix) + color) * wetDarken;
        float glow = d4ActorRimGlow(nfin, height);
        float3 lit = mad(0.25, highlight, lerp(color, float3(0.267358005, 0.363604009, 0.388909996), frost));
        float roughWet = (wet * (metalness * 0.0840000138 - 0.280000031) + 1.0) * lerp(roughDetail, 0.100000001, blood);
        float metalSat = saturate(metalness * 1.20000005);
        float4 over = d4ActorOverrideColor();

        D4ActorSurface s;
        s.albedo = lerp(lit, over.xyz, over.w * glow);
        s.roughness = lerp(roughWet, 0.800000012, frost);
        s.metal = metalSat - metalSat * frost;
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvf;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017) * em + proximity * flashBoosted) /
                         d4Exposure(tex151, exposureSampler) +
                     glow;
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = A.alpha(d4Sample(albedo, uvA.zw).w, mask, emNoise, noise1, noise2, i);
        return s;
    }
};
