// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_opaque_scale_wipe_vertAnim` (V5 round 3, fork H): a prop wiped in on the forward layer.
// Its swipe and its edge, eaten by a noise and kept under a mask, make the alpha; its colour
// is the colour map's gradient at a V the colour mask moves, fogged.
// Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/particle_legacy";

/// The scale wipe's UV pairs, packed from TEXCOORD8 (vfxPair): the swipe's, the mask's, the
/// edge's, the colour mask's and the noise's.
public struct VfxPropWipeUvs
{
    [ForceInline] public static float2 swipe(Interpolants i) { return vfxPair(i, 0); }
    [ForceInline] public static float2 mask(Interpolants i) { return vfxPair(i, 2); }
    [ForceInline] public static float2 edge(Interpolants i) { return vfxPair(i, 3); }
    [ForceInline] public static float2 colorMask(Interpolants i) { return vfxPair(i, 5); }
    [ForceInline] public static float2 noise(Interpolants i) { return vfxPair(i, 6); }
};

/// `prop_opaque_scale_wipe_vertAnim`: the swipe plus the edge by the noise, by the noise again,
/// under the mask squared, by alpha lerp; its colour the colour map's left edge at the uber's V
/// (Color Gradient V by the actor's scale, moved by the colour mask), by Color Intensity.
public struct VfxPropScaleWipe : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float noise = sampleMapWith(vfx::wipeNoiseMap, vfxNoiseSampler, VfxPropWipeUvs.noise(i)).x;
        float edge = sampleMap(vfx::wipeEdgeMap, VfxPropWipeUvs.edge(i)).x;
        float swept = (sampleMap(vfx::alphaSwipeMap, VfxPropWipeUvs.swipe(i)).x + edge * noise) * noise;
        float mask = sampleMapWith(vfx::wipeMaskMap, vfxShapeSampler, VfxPropWipeUvs.mask(i)).x;
        float alpha = mat(AlphaLerp) * saturate((mask * mask) * saturate(swept));
        float under = 1.0 - mat(ColorGradientV) * actor::vfxValues().z;
        float colorMask = sampleMap(vfx::colorMaskMap, VfxPropWipeUvs.colorMask(i)).x;
        float v = (colorMask - under) * mat(ColorMaskAmountOnGradientV) + under;
        float intensity = min(max(mat(ColorIntensity), 0.0), kLegacyGlowMax);
        float3 rgb = sampleMapWith(vfx::colorMap, gradientSampler, float2(0.0, v)).xyz * intensity;
        return float4(VfxBlendFogPlain.apply(i, rgb), alpha);
    }
};
