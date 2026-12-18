// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `actor_gBuffer_lit_vertexAnimation_additiveMask` drawn forward (V5 round 3, fork L5): the
// skinned uber's colour (read along its gradient, or its map) under a second colour laid over it
// by an additive mask, recoloured; its noises dithered into the coverage (lerped toward white,
// and lifted by Alpha Lerp where the mask is not); a shape map for the forward alpha; a glow
// from two emissive masks, the mask choosing; lit by the lit uber's tail
// (graphs/vfx/actor_blend_lit.slang). No distortion. The UV pairs are packed from TEXCOORD8
// (D4_VFX_PAIR_<role>). Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_blend_lit";

#ifndef D4_VFX_PAIR_additiveColor
#define D4_VFX_PAIR_additiveColor 0
#endif
#ifndef D4_VFX_PAIR_additiveMask
#define D4_VFX_PAIR_additiveMask 0
#endif
#ifndef D4_VFX_PAIR_additiveGlow
#define D4_VFX_PAIR_additiveGlow 0
#endif
#ifndef D4_VFX_PAIR_normalAlt
#define D4_VFX_PAIR_normalAlt 0
#endif

/// The additive-mask uber's UV pairs.
public struct VfxAdditiveMaskUvs
{
    float2 noise1, noise2, color, shape, colorMask, additiveColor, additiveMask, mask, additiveGlow, normal;

    __init(Interpolants i)
    {
        noise1 = vfxPair(i, D4_VFX_PAIR_noise1);
        noise2 = vfxPair(i, D4_VFX_PAIR_noise2);
        color = vfxPair(i, D4_VFX_PAIR_color);
        shape = vfxPair(i, D4_VFX_PAIR_shape);
        colorMask = vfxPair(i, D4_VFX_PAIR_colorMask);
        additiveColor = vfxPair(i, D4_VFX_PAIR_additiveColor);
        additiveMask = vfxPair(i, D4_VFX_PAIR_additiveMask);
        mask = vfxPair(i, D4_VFX_PAIR_mask);
        additiveGlow = vfxPair(i, D4_VFX_PAIR_additiveGlow);
        // Normal 1's set by its switch, each axis clamped where its switch says.
        float2 n = mat(ZSwitchUVsetsNormal1) == UvSet.Second ? vfxPair(i, D4_VFX_PAIR_normalAlt) : vfxPair(i, D4_VFX_PAIR_normal);
        normal = float2(matOn(Normal1UClamped) ? saturate(n.x) : n.x, matOn(Normal1VClamped) ? saturate(n.y) : n.y);
    }
};

/// `actor_gBuffer_lit_vertexAnimation_additiveMask`: the skinned actor's values, noises 1 and 2
/// blended (VfxNoiseTwo) for the gradient's U, the colour map toward the additive colour by the
/// additive mask; the noises' alpha (lerped toward white) plus Alpha Lerp off the mask, dithered
/// with the vertex's and the remote player's fade (clipped); the forward alpha of the shape map;
/// the glow of the emissive mask toward the second by the additive mask, by the actor's value.
public struct VfxActorAdditiveMaskLit : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        VfxAdditiveMaskUvs uv = VfxAdditiveMaskUvs(i);
        float3 values = VfxActorSkinned.values(i);
        VfxShape v;
        v.noise1 = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, uv.noise1).x;
        v.noise2 = VfxNoiseTwo.sample(uv.noise2);
        float shaped = saturate(mat(AlphaShapeNoiseMultiplier) * VfxNoiseTwo.shape(v.noise1, v.noise2));
        float colorMask = sampleMap(vfx::colorMaskMap, uv.colorMask).x;
        float under = 1.0 - mat(ColorGradientV) * values.z;
        float2 gradient = vfxGradientClamp(float2(shaped, (colorMask - under) * mat(ColorMaskAmountOnGradientV) + under));

        bool graded = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient;
        float additive = sampleMap(vfx::additiveMaskMap, uv.additiveMask).x;
        float3 over = sampleMap(vfx::additiveColorMap, uv.additiveColor).xyz;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, graded ? gradient : uv.color).xyz;
        color = (over - color) * additive + color;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        // The coverage: the noises' alpha, lifted where the additive mask is not, dithered.
        float noiseAlpha = saturate(saturate(vfxAlphaNoise<VfxNoiseTwo>(v) * mat(AlphaShapeNoiseMultiplier)) +
                                    mat(AlphaLerp) * (1.0 - additive));
        float coverage = saturate(noiseAlpha * mat(AlphaBrightnessGlobal));
        float threshold = ditherThreshold(i.position().xy);
        float kept = ((i.color1().x >= threshold ? 1.0 : 0.0) * coverage) *
                     (mat(RemotePlayerAlphaFadeValue) >= threshold ? 1.0 : 0.0);
        portableClip(kept > 0.5 ? 1.0 : -1.0);

        float shape = sampleMapWith(vfx::shapeMap, vfxShapeSampler, uv.shape).x;
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, shape, gap, exposure);
        float emissive = sampleMap(emissiveMaskMap, uv.mask).x;
        float glow = values.x * ((sampleMap(vfx::additiveGlowMap, uv.additiveGlow).x - emissive) * additive + emissive);
        return vfxBlendLit<VfxLitFacingNone, VfxBlendLitPlain>(i, recolored, shape, glow, exposure, alpha,
                                                                unpackNormal(sampleMap(vfx::normalMap, uv.normal).xy),
                                                                mat(Roughness), mat(MultiMatMetallic00));
    }
};
