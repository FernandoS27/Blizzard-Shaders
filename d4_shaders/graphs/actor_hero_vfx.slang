// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' VFX layer (`hero_opaque_vfxLayer_vertAnim_noise_directional`): the
// standard hero surface, its emission and fresnel lift replaced by an effect laid
// over it, two scrolling noises through a colour gradient or map, masked by a
// shape and distorted.

implementing d4_shaders;
using namespace diablo4;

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

/// A layer map's UV by its type (LayerUv): the second set, around the bounds, else the first.
float2 heroVfxUv(float type, float4 uv0, float4 obj)
{
    return type == LayerUv.Second ? uv0.zw
         : type == LayerUv.BoundsCylinder ? actor::boundsCylinderUv(obj)
         : uv0.xy;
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
        float2 distortXy = sampleMapWith(tex105, uvNoiseSampler,
                                        matTexTransform(D4_MATTEX_VFX_DISTORTION,
                                                          heroVfxUv(mat(ChrGlobalUVType), uv0, obj))).xy * 2.0 - 1.0;
        o.offset = float2((mat(UVDistortion1UStrength) * distortXy.x) * mat(UVDistortionGlobalStrength),
                          (mat(UVDistortion1VStrength) * distortXy.y) * mat(UVDistortionGlobalStrength));
        float2 uvNoise = heroVfxUv(mat(ChrNoiseUVType), uv0, obj);
        o.noise2 = sampleMapWith(tex198, uvNoiseSampler,
                                heroVfxMove(D4_MATTEX_VFX_NOISE2, uvNoise, mat(UVDistortionNoise2Strength) * o.offset)).x;
        o.noise1 = sampleMapWith(tex197, uvNoiseSampler,
                                heroVfxMove(D4_MATTEX_VFX_NOISE1, uvNoise, mat(UVDistortionNoise1Strength) * o.offset)).x;
        float2 uvShape = heroVfxUv(mat(ChrShapeMaskUVType), uv0, obj) + mat(UVDistortionShapeStrength) * o.offset;
        float shape = tex93.SampleBias(dissolveSampler, matTexTransform(D4_MATTEX_VFX_SHAPE, uvShape), gStatic[107].w - 2.0).x +
                      mat(MaskAdd);
        float mask = saturate((shape / ((1.0 / mat(MaskBias) - 2.0) * (1.0 - shape) + 1.0)) * mat(MaskStrength));
        o.mask = mask;
        float gradientU = saturate(mat(ColorGradientUScalar) *
                                   (saturate((max(mat(Noise1ColorGradientMultiply) * o.noise1, o.noise2 * mat(Noise2ColorGradientMultiply)) - 0.5) *
                                                 (mat(ColorAlphaContrast) + 1.0) +
                                             0.5) +
                                    mat(ColorGradientUAdd)));
        o.uvGlobal = heroVfxUv(mat(ChrGlobalUVType), uv0, obj);
        float3 layerMap = sampleMapWith(tex90, uvNoiseSampler,
                                       heroVfxMove(D4_MATTEX_VFX_COLOR, o.uvGlobal, mat(UVDistortionColorStrength) * o.offset)).xyz;
        float3 layerGradient = sampleMapWith(tex90, dissolveSampler, float2(gradientU, mat(ColorGradientV))).xyz;
        o.color = mat(ChrColorMethod) == ColorMethod.Gradient ? layerGradient : layerMap;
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
        return sampleMap(tex202, heroVfxMove(D4_MATTEX_VFX_EMISSIVE, uvGlobal, mat(UVDistortionEmissiveStrength) * offset)).x;
    }
};

/// What the layer's alpha test compares: the albedo's alpha, or the layer's shape and noises.
/// `layerUnderDye`: the layer's colour lies on the albedo under the dye, not over it (its
/// detail normal and roughness then sum in another order too).
public interface IHeroVfxAlpha
{
    static float alpha(float albedoAlpha, float mask, float emNoise, float noise1, float noise2, Interpolants i);
    static bool layerUnderDye();
}

namespace diablo4::actor
{
/// The noises' alpha, lifted to white and contrasted, leaning to the emission's by
/// the fresnel influence.
float heroVfxNoiseAlpha(float emNoise, float noise1, float noise2)
{
    float alpha1 = mat(Noise1AlphaMultiply) * noise1, alpha2 = mat(Noise2AlphaMultiply) * noise2;
    float white = max(mat(Noise1AlphaLerpToWhite) * (1.0 - alpha1) + alpha1,
                      mat(Noise2AlphaLerpToWhite) * (1.0 - alpha2) + alpha2);
    float noise = saturate((white - 0.5) * (mat(AlphaContrast) + 1.0) + 0.5);
    return (emNoise - noise) * mat(FresnelAlphaInfluence) + noise;
}
} // namespace diablo4::actor

/// The albedo's alpha, times the noises' under the shape, through a hero dissolve.
public struct HeroVfxAlphaOf<D : IHeroDissolve> : IHeroVfxAlpha
{
    public static float alpha(float albedoAlpha, float mask, float emNoise, float noise1, float noise2, Interpolants i)
    {
        float layer = actor::heroVfxNoiseAlpha(emNoise, noise1, noise2) * albedoAlpha;
        return D.alpha((layer - albedoAlpha) * mask + albedoAlpha, actor::boundsAngle(i.texcoord7()), i);
    }
    public static bool layerUnderDye() { return false; }
};

/// `_ditherBlur`: the noises' alpha over the albedo's under the shape; every other
/// pixel, in a checker.
public struct HeroVfxAlphaDitherBlur : IHeroVfxAlpha
{
    public static float alpha(float albedoAlpha, float mask, float emNoise, float noise1, float noise2, Interpolants i)
    {
        float layer = actor::heroVfxNoiseAlpha(emNoise, noise1, noise2);
        float base = mat(ChrVfxLayerAlphaLerp) * (albedoAlpha - 1.0) + 1.0;
        return ((layer - base) * mask + base) * MountOpacityChecker.alpha(albedoAlpha, i);
    }
    public static bool layerUnderDye() { return true; }
};

public struct HeroVfxLayer<D : IHeroDissolve> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i) { return HeroVfxLayerWith<HeroVfxAlphaOf<D>>.evaluate(i); }
};

/// Metal and albedo in TEXCOORD12, the normal in 13's xy, AO in 16's zw; detail sets 1
/// and 2 in 17, the dye mask and set 3 in 18.
public struct HeroVfxLayerWith<A : IHeroVfxAlpha> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = i.texcoord12(), uvC = i.texcoord17(), uvD = float4(i.texcoord18().zw, i.texcoord18().xy);
        float2 uvNormal = i.texcoord13().xy, uvAo = i.texcoord16().zw;
        float vertexMask = i.texcoord11().z;

        actor::DetailSets sets = actor::DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map, then each detail set's map laid over it (the second
        // stepwise too where the layer goes under the dye).
        float3 baseN = unpackNormal(sampleMap(normal, uvNormal).xy);
        float3 n = A.layerUnderDye() ? sets.laidStepwise(baseN) : sets.laidLastStepwise(baseN);

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float ao = sampleMap(ao, uvAo).x;
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0.xy));

        HeroVfxLayerNode layer = HeroVfxLayerNode.make(uv0, objectPos);
        float mask = layer.mask, noise1 = layer.noise1, noise2 = layer.noise2;
        float3 layerColor = layer.color;
        float colorWeight = layer.colorWeight;

        // The dye: a ramp coordinate from the dye texture by the material's levels,
        // the channel's ramp of three colours and its roughness offset.
        float3 albedoMap = sampleMap(albedo, uvA.zw).xyz;
        float3 under = A.layerUnderDye() ? lerp(albedoMap, layerColor, colorWeight) : albedoMap;
        actor::Dye dye = actor::Dye(uv0.xy, sets.mask, under, sampleMap(roughness, uv0.xy).x);

        // Emission: the layer's noise through its map, over the emissive mask.
        float emWeight = layer.emWeight, emNoise = layer.emNoise;
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy;
        float layerEm = (mat(ChrVfxLayerEmissiveMultiplier) * emNoise) * layer.emissiveMap();
        float emTerm = lerp(sampleMap(tex86, uvEm).x * mat(ChrVfxLayerEmissiveTextureMultiplier), layerEm, emWeight);

        float roughDetail = A.layerUnderDye() ? saturate(((sets.rough1() + sets.rough2()) + dye.roughness) + sets.rough3())
                                              : sets.roughnessMount(dye.roughness);
        float3 nFrosted = frost.normal(n, objectPos);
        float3 base = dye.over(under);
        float3 nvFrosted = mul(nFrosted, tbn);
        float3 color = A.layerUnderDye() ? base : lerp(base, layerColor, colorWeight);
        float3 nvFrostedUnit = normalize(nvFrosted);
        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : sampleMap(metal, uvA.xy).x;
        float metalness = metalMap - metalMap * blood.cover;
        float height = actor::boundsHeight(objectPos);
        color = blood.albedo(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float highlightFresnel = actor::highlightFresnel(gDotV);
        float3 highlight = actor::highlightColor() * highlightFresnel;
        color = hit.over(color) * wet.darkening(metalness);
        float glow = actor::rimGlow(nvFrostedUnit, height);
        float3 lit = actor::highlighted(frost.albedo(color), highlight);
        float roughWet = wet.smoothing(metalness) * blood.roughness(roughDetail);
        float4 over = actor::overrideColor();

        actor::Surface s;
        s.albedo = lerp(lit, over.xyz, over.w * glow);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         blood.emissionScale() * emTerm + hit.emission()) /
                         readExposure(tex151, exposureSampler) +
                     glow;
        s.visible = fadeKept(i);
        s.alpha = A.alpha(sampleMap(albedo, uvA.zw).w, mask, emNoise, noise1, noise2, i);
        return s;
    }
};
