// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The old actors that distort the scene by maps on their own UVs (V6, fork L):
// `actor_postDistortion_color` and `actor_simpleMaskedDistortion`.
// Root: roots/vfx/screen_vector_ps.slang.

#include "prelude.slangh"

/// What their vertex programs pass: the UV pairs two to a TEXCOORD from 8, and the actor's
/// dissolve in TEXCOORD3.
public struct VfxLegacyMaskedLayout
{
    [ForceInline] public static float2 pair(Interpolants i, int k) { return vfxPackedPair(i, 8, k); }
    [ForceInline] public static float dissolveAmount(Interpolants i) { return i.texcoord3().x; }
};

/// `actor_postDistortion_color`: two distortion maps' pushes, summed (pairs 0 and 1); the shape
/// (2) cut by the dissolve (3), whose amount fades over its own soft distance, by Alpha
/// Brightness and softened against the scene.
public struct VfxLegacyPostDistortion : IScreenVectorGraph
{
    /// How much of the dissolve's amount is left where the scene lies @p gap behind.
    static float dissolveKept(float gap)
    {
        float edge = matOn(UseAlpha2SoftDistance) ? forward::softFade(gap, mat(Alpha2SoftDistance)) : 1.0;
        return matOn(InvertSoftAlpha2) ? 1.0 - edge : edge;
    }

    public static float4 evaluate(Interpolants i)
    {
        float gap = vfx::gapBehind(i);
        float value = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, VfxLegacyMaskedLayout.pair(i, 3)).x;
        float amount = (mat(AlphaDissolve) * VfxLegacyMaskedLayout.dissolveAmount(i)) * dissolveKept(gap);
        float shape = sampleMap(vfx::shapeMap, VfxLegacyMaskedLayout.pair(i, 2)).x;
        float coverage = saturate((shape * vfx::uberDissolve(amount, value)) * mat(AlphaBrightness));

        float2 push = vfx::mapPush1(VfxLegacyMaskedLayout.pair(i, 0)) + vfx::mapPush2(VfxLegacyMaskedLayout.pair(i, 1));
        return float4(push * actor::vfxValues().y, 0.0, legacy::softened(coverage, gap) * i.fade());
    }
};

/// `actor_simpleMaskedDistortion`: the distortion map (pair 2), its UV pushed by a noise (0) that
/// only ever adds, by the shape (3), a second mask (1) and the soft edge. It covers whole: the
/// masks weaken the vector.
public struct VfxLegacySimpleMasked : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 noise = sampleMap(vfx::distortionMap1, VfxLegacyMaskedLayout.pair(i, 0)).xy;
        float2 uv = mat(UVDistortion1UVStrength) * noise + VfxLegacyMaskedLayout.pair(i, 2);
        float3 bent = (toSigned(sampleMap(vfx::screenPushMap, uv).xyz) * mat(UVDistortionNoiseStrength)) * actor::vfxValues().y;
        float shape = sampleMap(vfx::alphaShapeMap, VfxLegacyMaskedLayout.pair(i, 3)).x;
        float mask = sampleMap(vfx::noiseMap1, VfxLegacyMaskedLayout.pair(i, 1)).x;
        return float4(((bent * shape) * mask) * vfx::softEdge(i), 1.0);
    }
};
