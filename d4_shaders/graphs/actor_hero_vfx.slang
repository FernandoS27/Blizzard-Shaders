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
        HeroVfxLayerNode o;
        float2 distortXy = d4SampleWith(tex105, uvNoiseSampler,
                                        d4MatTexTransform(D4_MATTEX_VFX_DISTORTION,
                                                          heroVfxUv(mat(ChrGlobalUVType), uv0, obj))).xy * 2.0 - 1.0;
        o.offset = float2((mat(UVDistortion1UStrength) * distortXy.x) * mat(UVDistortionGlobalStrength),
                          (mat(UVDistortion1VStrength) * distortXy.y) * mat(UVDistortionGlobalStrength));
        float2 uvNoise = heroVfxUv(mat(ChrNoiseUVType), uv0, obj);
        o.noise2 = d4SampleWith(tex198, uvNoiseSampler,
                                heroVfxMove(D4_MATTEX_VFX_NOISE2, uvNoise, mat(UVDistortionNoise2Strength) * o.offset)).x;
        o.noise1 = d4SampleWith(tex197, uvNoiseSampler,
                                heroVfxMove(D4_MATTEX_VFX_NOISE1, uvNoise, mat(UVDistortionNoise1Strength) * o.offset)).x;
        float2 uvShape = heroVfxUv(mat(ChrShapeMaskUVType), uv0, obj) + mat(UVDistortionShapeStrength) * o.offset;
        float shape = tex93.SampleBias(dissolveSampler, d4MatTexTransform(D4_MATTEX_VFX_SHAPE, uvShape), gStatic[107].w - 2.0).x +
                      mat(MaskAdd);
        float mask = saturate((shape / ((1.0 / mat(MaskBias) - 2.0) * (1.0 - shape) + 1.0)) * mat(MaskStrength));
        o.mask = mask;
        float gradientU = saturate(mat(ColorGradientUScalar) *
                                   (saturate((max(mat(Noise1ColorGradientMultiply) * o.noise1, o.noise2 * mat(Noise2ColorGradientMultiply)) - 0.5) *
                                                 (mat(ColorAlphaContrast) + 1.0) +
                                             0.5) +
                                    mat(ColorGradientUAdd)));
        o.uvGlobal = heroVfxUv(mat(ChrGlobalUVType), uv0, obj);
        float3 layerMap = d4SampleWith(tex90, uvNoiseSampler,
                                       heroVfxMove(D4_MATTEX_VFX_COLOR, o.uvGlobal, mat(UVDistortionColorStrength) * o.offset)).xyz;
        float3 layerGradient = d4SampleWith(tex90, dissolveSampler, float2(gradientU, mat(ColorGradientV))).xyz;
        o.color = mat(ChrColorMethod) == 2.0 ? layerGradient : layerMap;
        float colorLerp = mat(ChrVfxLayerColorLerp);
        o.colorWeight = ((mask - (colorLerp * 2.0) * mask) + (1.0 - mask) * mad(colorLerp, 2.0, -1.0)) * colorLerp +
                        (colorLerp * 2.0) * mask;

        // The emission's weight and noise.
        float emLerp = mat(ChrVfxLayerEmissiveLerp);
        o.emWeight = emLerp * (((mask - (mask * 2.0) * emLerp) + mad(emLerp, 2.0, -1.0) * (1.0 - mask)) + mask * 2.0);
        o.emNoise = saturate((max(mat(Noise1EmissiveMultiply) * o.noise1, mat(Noise2EmissiveMultiply) * o.noise2) - 0.5) *
                                 (mat(EmissiveAlphaContrast) + 1.0) +
                             0.5);
        return o;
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
    float alpha1 = mat(Noise1AlphaMultiply) * noise1, alpha2 = mat(Noise2AlphaMultiply) * noise2;
    float white = max(mat(Noise1AlphaLerpToWhite) * (1.0 - alpha1) + alpha1,
                      mat(Noise2AlphaLerpToWhite) * (1.0 - alpha2) + alpha2);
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
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = i.texcoord12(), uvC = i.texcoord17(), uvD = float4(i.texcoord18().zw, i.texcoord18().xy);
        float2 uvNormal = i.texcoord13().xy, uvAo = i.texcoord16().zw;
        float vertexMask = i.texcoord11().z;

        D4DetailSets sets = D4DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map, then each detail set's map laid over it (the second
        // stepwise too where the layer goes under the dye).
        float3 baseN = d4UnpackNormal(d4Sample(normal, uvNormal).xy);
        float3 n = A.layerUnderDye() ? sets.laidStepwise(baseN) : sets.laidLastStepwise(baseN);

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uvAo).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0.xy);

        HeroVfxLayerNode layer = HeroVfxLayerNode.make(uv0, obj);
        float mask = layer.mask, noise1 = layer.noise1, noise2 = layer.noise2;
        float3 layerColor = layer.color;
        float colorWeight = layer.colorWeight;

        // The dye: a ramp coordinate from the dye texture by the material's levels,
        // the channel's ramp of three colours and its roughness offset.
        float3 albedoMap = d4Sample(albedo, uvA.zw).xyz;
        float3 under = A.layerUnderDye() ? lerp(albedoMap, layerColor, colorWeight) : albedoMap;
        D4Dye dye = D4Dye(uv0.xy, sets.mask, under, d4Sample(roughness, uv0.xy).x);

        // Emission: the layer's noise through its map, over the emissive mask.
        float emWeight = layer.emWeight, emNoise = layer.emNoise;
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;
        float layerEm = (mat(ChrVfxLayerEmissiveMultiplier) * emNoise) * layer.emissiveMap();
        float emTerm = lerp(d4Sample(tex86, uvEm).x * mat(ChrVfxLayerEmissiveTextureMultiplier), layerEm, emWeight);

        float roughDetail = A.layerUnderDye() ? saturate(((sets.rough1() + sets.rough2()) + dye.roughness) + sets.rough3())
                                              : sets.roughnessMount(dye.roughness);
        float3 nFrosted = d4FrostNormal(n, frost, obj);
        float3 base = dye.over(under);
        float3 nvFrosted = mul(nFrosted, tbn);
        float3 color = A.layerUnderDye() ? base : lerp(base, layerColor, colorWeight);
        float3 nvFrostedUnit = normalize(nvFrosted);
        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : d4Sample(metal, uvA.xy).x;
        float metalness = metalMap - metalMap * blood;
        float height = d4BoundsHeight(obj);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float wet = d4ActorWetness();
        float highlightFresnel = d4ActorHighlightFresnel(gDotV);
        float3 highlight = d4HighlightColor() * highlightFresnel;
        color = hit.over(color) * d4WetDarken(metalness, wet);
        float glow = d4ActorRimGlow(nvFrostedUnit, height);
        float3 lit = d4Highlighted(d4Frosted(color, frost), highlight);
        float roughWet = d4WetRoughness(metalness, wet) * d4BloodiedRoughness(roughDetail, blood);
        float4 over = d4ActorOverrideColor();

        D4ActorSurface s;
        s.albedo = lerp(lit, over.xyz, over.w * glow);
        s.roughness = d4FrostedRoughness(roughWet, frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         d4BloodEmissionScale(blood) * emTerm + hit.emission()) /
                         d4Exposure(tex151, exposureSampler) +
                     glow;
        s.visible = d4FadeKept(i);
        s.alpha = A.alpha(d4Sample(albedo, uvA.zw).w, mask, emNoise, noise1, noise2, i);
        return s;
    }
};
