// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `vfx_actor_unique_lilithCascade` (V5 round 3, fork L4): the uber's shape on a skinned actor's
// values, its two noises blended by Noise Uber Blend Mode, the linear dissolve, a character
// dissolve swipe (`46`) over the alpha and the colour gradient, and the emissive mask swept
// along the second UV set's V by Emissive Swipe; the alpha dithered against the soft edge, not
// faded. Lit by the lit uber's tail (graphs/vfx/actor_blend_lit.slang) under the dimming lights
// (VfxBlendLitDimmed), with no Helltide darkening. The UV pairs are packed from TEXCOORD8
// (D4_VFX_PAIR_<role>); the vertex fresnel's emissive (x) and alpha (y) after them
// (D4_VFX_FRESNEL). Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_blend_lit_folded";

// The character dissolve swipe's pair.
#ifndef D4_VFX_PAIR_swipe
#define D4_VFX_PAIR_swipe 0
#endif

/// The cascade's own interpolant: the vertex's second UV set.
struct VfxLilithCascadeLayout
{
    [ForceInline] static float2 uv1(Interpolants i) { return i.texcoord7().xy; }
};

namespace diablo4::cascade
{
/// The alpha is kept where this much of the soft edge's inverse reaches the dither threshold.
static const float kDitherSoftScale = 1.5;

/// The character dissolve swipe at the pixel, 0..1.
float swipe(Interpolants i)
{
    return saturate(sampleMapWith(vfx::characterSwipeMap, vfxShapeSampler, vfxPair(i, D4_VFX_PAIR_swipe)).x +
                    mat(CharacterDissolveSwipe));
}
} // namespace diablo4::cascade

/// Lilith's cascade.
public struct VfxActorLilithCascade : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 values = VfxActorSkinned.values(i);
        float noise2 = sampleMapWith(vfx::noiseMap2, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_noise2)).x;
        float noise1 = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_noise1)).x;
        float2 shapeUv = mat(ZSwitchUVsetsAlpha1) == UvSet.Second ? vfxPair(i, D4_VFX_PAIR_shapeAlt) : vfxPair(i, D4_VFX_PAIR_shape);
        float shape = vfx::shapeMap.SampleBias(vfxShapeSampler, shapeUv, scene::mipBias() - 2.0).x;
        portableClip(shape - kShapeCutoff);
        float dissolve = vfx::linearDissolve(VfxLayout.dissolveAmount(i),
                                             sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_dissolve)).x);
        float swipe = cascade::swipe(i);

        float shapeNoise = mat(AlphaShapeNoiseMultiplier) * saturate(vfxNoiseBlend(noise1, noise2));
        float shaped = saturate((shape * shapeNoise - shapeNoise) * mat(ShapeMaskColorGradientInfluence) + shapeNoise);
        float colorMask = sampleMap(vfx::colorMaskMap, vfxPair(i, D4_VFX_PAIR_colorMask)).x;
        float under = 1.0 - mat(ColorGradientV) * values.z;
        float2 gradient = vfxGradientClamp(float2(((shaped * dissolve) * swipe - shaped) * mat(ColorDissolveInfluence) + shaped,
                                                  (colorMask - under) * mat(ColorMaskAmountOnGradientV) + under));
        bool graded = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, graded ? gradient : vfxPair(i, D4_VFX_PAIR_color)).xyz;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        float4 vertexFresnel = i.texcoord(D4_VFX_FRESNEL);
        float sweep = saturate((VfxLilithCascadeLayout.uv1(i).y - 1.0) + mat(EmissiveSwipe));
        float glow = vfxGlow((sampleMap(emissiveMaskMap, vfxPair(i, D4_VFX_PAIR_mask)).x * sweep) * values.x, vertexFresnel.x);

        float white = saturate(vfxNoiseBlend(towardOne(noise1, mat(Noise1AlphaLerpToWhite)), towardOne(noise2, mat(Noise2AlphaLerpToWhite))));
        float unlit = saturate((shape * mat(AlphaShapeNoiseMultiplier)) * white) * dissolve;
        float fresnelAlpha = mat(ZSwitchActorFresnelAlphaMethod) == FresnelMethod.None ? 1.0 : vertexFresnel.y;
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float edge = (1.0 - forward::softFade(gap, mat(AlphaSoftDistance))) * cascade::kDitherSoftScale;
        float alpha = ((unlit * swipe) * fresnelAlpha) * (edge >= ditherThreshold(i.position().xy) ? 1.0 : 0.0);
        return vfxBlendLit<VfxLitFacingTwoSided, VfxBlendLitDimmed>(
            i, recolored, 0.0, glow, viewExposure(), alpha, unpackNormal(sampleMap(vfx::normalMap, vfxPair(i, D4_VFX_PAIR_normal)).xy),
            mat(Roughness), mat(MultiMatMetallic00));
    }
};
