// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `MM_3noise_vfx_actor_blend_uber_unlit_vertexAnim_skinEnabled_twoSided` and
// `MM_inarius_uvScale_3noise_...` (V5 round 3, fork L3): the skinned `_vertexAnim` forward uber
// (graphs/vfx/actor_blend.slang) with a third noise (118) multiplied into the shape's and the
// alpha's noise, each noise and distortion map on the first or second of its sets, the shape
// unclipped and moved by Alpha 1 Offset, and no hue shift. Inarius' form scales the
// distortion's sets, moves its noises by the vertex's alpha and fades its wings toward the
// bounds. Its root is roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_blend_recolored";

#ifndef D4_VFX_PAIR_noise1Alt
#define D4_VFX_PAIR_noise1Alt 0
#endif
#ifndef D4_VFX_PAIR_noise2Alt
#define D4_VFX_PAIR_noise2Alt 0
#endif
#ifndef D4_VFX_PAIR_noise3
#define D4_VFX_PAIR_noise3 0
#endif
#ifndef D4_VFX_PAIR_noise3Alt
#define D4_VFX_PAIR_noise3Alt 0
#endif
#ifndef D4_VFX_PAIR_distortionAlt
#define D4_VFX_PAIR_distortionAlt 0
#endif
#ifndef D4_VFX_PAIR_distortion2Alt
#define D4_VFX_PAIR_distortion2Alt 0
#endif

namespace diablo4::vfx
{
/// Inarius' vertex alpha: red by 4 by blue, as its vertex program reads it
/// (vertex::kInariusAlphaScale).
static const float kInariusAlphaScale = 4.0;
} // namespace diablo4::vfx

/// Where the three-noise forms read their sets: a noise's first, or its second where its switch
/// picks it; a distortion map's first or second, (0, 0) for any other choice.
public struct VfxThreeNoiseLayout
{
    static float2 noiseSet(Interpolants i, float set, int first, int second)
    {
        return set == UvSet.Second ? vfxPair(i, second) : vfxPair(i, first);
    }
    static float2 distortionSet(Interpolants i, float set, int first, int second)
    {
        return set == UvSet.First ? vfxPair(i, first) : set == UvSet.Second ? vfxPair(i, second) : float2(0.0, 0.0);
    }
    public static float2 noise1(Interpolants i) { return noiseSet(i, mat(ZSwitchUVsetsNoise1), D4_VFX_PAIR_noise1, D4_VFX_PAIR_noise1Alt); }
    public static float2 noise2(Interpolants i) { return noiseSet(i, mat(ZSwitchUVsetsNoise2), D4_VFX_PAIR_noise2, D4_VFX_PAIR_noise2Alt); }
    public static float2 noise3(Interpolants i) { return noiseSet(i, mat(ZSwitchUVsetsNoise3), D4_VFX_PAIR_noise3, D4_VFX_PAIR_noise3Alt); }
    public static float2 distortion1(Interpolants i)
    {
        return distortionSet(i, mat(ZSwitchUVsetsUVDistortion1), D4_VFX_PAIR_distortion, D4_VFX_PAIR_distortionAlt);
    }
    public static float2 distortion2(Interpolants i)
    {
        return distortionSet(i, mat(ZSwitchUVsetsUVDistortion2), D4_VFX_PAIR_distortion2, D4_VFX_PAIR_distortion2Alt);
    }
    /// The skinned vertex's object position (VfxSkinnedPositionNormalRaw).
    public static float3 objectPosition(Interpolants i) { return i.texcoord7().xyz; }
};

/// What a three-noise form adds to the plain one's sets and alpha.
public interface IVfxThreeNoiseForm
{
    /// A distortion map's set as it is read.
    static float2 distortionSet(float2 uv) { return uv; }
    /// How far the vertex moves noise 1's and 2's sets.
    static float2 noiseShift(Interpolants i) { return float2(0.0, 0.0); }
    /// Noise 3's set.
    static float2 noise3Set(Interpolants i) { return VfxThreeNoiseLayout.noise3(i); }
    /// What the written alpha is faded by, over the depth gap @p gap.
    static float softAlpha(Interpolants i, float gap) { return 1.0; }
}

/// `MM_3noise`: as it is.
public struct VfxThreeNoisePlain : IVfxThreeNoiseForm
{
};

/// `MM_inarius_uvScale_3noise`: the distortion's sets by UV Scale Global; noise 1 and 2 moved by
/// the vertex's alpha (Alpha 1 U and V Offset, each by its Mult Offset); noise 3 on its first set
/// alone; where Use Soft Alpha is on, the alpha faded toward the bounds' max from their centre
/// (eased by Inariud Wings Size) and against the scene, by Alpha Multiplier.
public struct VfxThreeNoiseInarius : IVfxThreeNoiseForm
{
    public override static float2 distortionSet(float2 uv) { return uv * float2(mat(UvScaleGlobalU), mat(UvScaleGlobalV)); }
    public override static float2 noiseShift(Interpolants i)
    {
        float alpha = (i.color0().x * vfx::kInariusAlphaScale) * i.color0().z;
        return float2((alpha * mat(Alpha1UMultOffset)) * mat(Alpha1UOffset), (alpha * mat(Alpha1VMultOffset)) * mat(Alpha1VOffset));
    }
    public override static float2 noise3Set(Interpolants i) { return vfxPair(i, D4_VFX_PAIR_noise3); }
    public override static float softAlpha(Interpolants i, float gap)
    {
        float3 p = abs(VfxThreeNoiseLayout.objectPosition(i));
        float3 rim = actor::boundsMax().xyz;
        float3 fromCentre = p - (rim + actor::boundsMin().xyz) * 0.5;
        float3 fromRim = p - rim;
        float ratio = sqrt((fromCentre.x * fromCentre.x + fromCentre.y * fromCentre.y) + fromCentre.z * fromCentre.z) /
                      sqrt((fromRim.x * fromRim.x + fromRim.y * fromRim.y) + fromRim.z * fromRim.z);
        float wings = saturate((1.0 - ratio) + mat(InariudWingsSize));
        return matOn(UseSoftAlpha) ? (wings * saturate(gap)) * mat(AlphaMultiplier) : 1.0;
    }
};

/// The three-noise glow: the emissive mask by the emissive fresnel plus Fresnel Add Emissive;
/// without the fresnel, the mask alone (none where Fresnel Emissive Blend Mode adds).
float vfxThreeNoiseGlow(float mask, float fresnel)
{
    float alone = mat(FresnelEmissiveBlendMode) == FresnelBlend.Add ? 0.0 : 1.0;
    return mask * (mat(ZSwitchActorFresnelEmissiveMethod) == FresnelMethod.None ? alone : mat(FresnelAddEmissive) + fresnel);
}

/// The three-noise forward uber of form @p S: the skinned actor's values, both distortion maps,
/// the plain fog.
public struct VfxActorBlendThreeNoise<S : IVfxThreeNoiseForm> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 values = VfxActorSkinned.values(i);
        float2 map2 = toSigned(sampleMapWith(vfx::distortionMap2, vfxNoiseSampler, S.distortionSet(VfxThreeNoiseLayout.distortion2(i))).xy);
        float2 map1 = toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, S.distortionSet(VfxThreeNoiseLayout.distortion1(i))).xy);
        float2 offset = (mat(UVDistortionGlobalStrength) * values.y) *
                        float2(mat(UVDistortion1UStrength) * map1.x + mat(UVDistortion2UStrength) * map2.x,
                               mat(UVDistortion1VStrength) * map1.y + mat(UVDistortion2VStrength) * map2.y);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float2 shift = S.noiseShift(i);

        float dissolveMap = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler,
                                          offset * mat(UVDistortionDissolveStrength) + vfxPair(i, D4_VFX_PAIR_dissolve)).x;
        float noise2 = VfxNoiseTwo.sample((VfxThreeNoiseLayout.noise2(i) + shift) + offset * mat(UVDistortionNoise2Strength));
        float noise1 = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler,
                                     (offset * mat(UVDistortionNoise1Strength) + shift) + VfxThreeNoiseLayout.noise1(i)).x;
        float noise3 = sampleMapWith(vfx::noiseMap3, vfxNoiseSampler, offset * mat(UVDistortionNoise3Strength) + S.noise3Set(i)).x;
        float2 shapeUv = (float2(mat(Alpha1UOffset), mat(Alpha1VOffset)) + vfxPair(i, D4_VFX_PAIR_shape)) +
                         offset * mat(UVDistortionShapeStrength);
        float shape = vfx::shapeMap.SampleBias(vfxShapeSampler, shapeUv, scene::mipBias() - 2.0).x;

        float dissolve = vfx::uberDissolve((mat(AlphaDissolve) * VfxLayout.dissolveAmount(i)) * vfxBlendSoftness(gap), dissolveMap);
        float shapeNoise = saturate(((noise2 * mat(AlphaNoiseMultiplier)) * noise1) * noise3);
        float shaped = saturate((mat(AlphaShapeNoiseMultiplier) * shapeNoise) * shape);
        float colorMask = sampleMap(vfx::colorMaskMap, vfxPair(i, D4_VFX_PAIR_colorMask)).x;
        float under = 1.0 - mat(ColorGradientV) * values.z;
        float4 vertexFresnel = i.texcoord(D4_VFX_FRESNEL);
        float2 scale = VfxFormVertexAnim.fresnelColor(vertexFresnel);
        float2 gradient = vfxGradientClamp(float2(scale.x * ((shaped * dissolve - shaped) * mat(ColorDissolveInfluence) + shaped),
                                                  (colorMask - under) * mat(ColorMaskAmountOnGradientV) + under));

        float2 colorUv = offset * mat(UVDistortionColorStrength) + vfxPair(i, D4_VFX_PAIR_color);
        bool graded = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, graded ? gradient : colorUv).xyz;
        color = graded ? color : scale.y * color;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = VfxRecolorNoHue.recolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        float white1 = towardOne(noise1, mat(Noise1AlphaLerpToWhite));
        float white2 = towardOne(noise2, mat(Noise2AlphaLerpToWhite));
        float white3 = towardOne(noise3, mat(Noise3AlphaLerpToWhite));
        float alphaNoise = saturate(((white2 * mat(AlphaNoiseMultiplier)) * white1) * white3);
        float unlit = saturate((shape * mat(AlphaShapeNoiseMultiplier)) * alphaNoise) * dissolve;
        float shapedAlpha = unlit * VfxFormVertexAnim.fresnelAlpha(vertexFresnel);
        float glow = vfxThreeNoiseGlow(vfxEmissiveMask(i, values), VfxFormVertexAnim.fresnelEmissive(vertexFresnel));
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, shapedAlpha, gap, exposure) * S.softAlpha(i, gap);
        return float4(VfxBlendFogPlain.apply(i, vfxBlendColor(recolored, shapedAlpha, glow, exposure)), alpha);
    }
};
