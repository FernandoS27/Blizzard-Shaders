// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The `*_masking_nearMask` surfaces: the world-dyed surface, dithered away
// where it comes close to the camera.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

namespace diablo4::env
{
/// 1 where the surface shows: its depth eased over the near mask's Min..Max
/// and raised to its Power, against the dither's @p noise.
float nearMask(Interpolants i, float noise)
{
    float k = saturate((-i.viewPosition().z - mat(NearMaskMinENV)) / (mat(NearMaskMaxENV) - mat(NearMaskMinENV)));
    return pow(saturate(smoothCurve(k)), mat(NearMaskPowerENV)) < noise ? 0.0 : 1.0;
}
} // namespace diablo4::env

/// `prop_def_gbuff_basic_bluenoise_alphatest_masking_nearMask` and its
/// two-sided variant: the props' dyed surface and glow; the near mask and the
/// dither go into the alpha, which the blue noise eats.
public struct EnvPropBlueNoiseNearMask : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float threshold = ditherThreshold(i.position().xy);
        float noise = ditherNoise(i.position().xy);
        Surface s = env::dyedSurface<PropSetsAt7>(i, threshold);
        s.emission = env::propGlow(PropSetsAt7.set2(i).xy, threshold);
        s.alpha = s.coverage * env::nearMask(i, noise) * saturate(blueNoiseAlphaCut(noise) + s.alpha);
        s.coverage = 1.0;
        return s;
    }
};

/// `scene_def_gbuff_basic_masking_nearMask` and its alpha-tested variant: the
/// scene's dyed surface without a glow; the alpha (where EnvAlphaInfluence
/// says), the near mask and the dither go into the alpha.
public struct EnvSceneNearMask : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float threshold = ditherThreshold(i.position().xy);
        Surface s = env::dyedSurface<PropSetsAt7>(i, threshold);
        float alpha = saturate(mat(AlphaScalar) * s.alpha);
        float visible = s.coverage;
        s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
        s.alpha = alpha * env::nearMask(i, ditherNoise(i.position().xy)) * visible *
                  lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.coverage = 1.0;
        return s;
    }
};
