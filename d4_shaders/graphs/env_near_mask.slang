// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The `*_masking_nearMask` surfaces: the world-dyed surface, dithered away
// where it comes close to the camera.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// 1 where the surface shows: its depth eased over the near mask's Min..Max
/// and raised to its Power, against the dither's @p noise.
float d4NearMask(D4Interpolants i, float noise)
{
    float k = saturate((-i.viewPosition().z - mat(NearMaskMinENV)) / (mat(NearMaskMaxENV) - mat(NearMaskMinENV)));
    return pow(saturate(k * k * (3.0 - k * 2.0)), mat(NearMaskPowerENV)) < noise ? 0.0 : 1.0;
}

/// `prop_def_gbuff_basic_bluenoise_alphatest_masking_nearMask` and its
/// two-sided variant: the props' dyed surface and glow; the near mask and the
/// dither go into the alpha, which the blue noise eats.
public struct EnvPropBlueNoiseNearMask : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float threshold = d4DitherThreshold(i.position().xy);
        float noise = d4DitherNoise(i.position().xy);
        D4Surface s = d4DyedSurface<PropSetsAt7>(i, threshold);
        s.emission = d4PropGlow(PropSetsAt7.set2(i).xy, threshold);
        s.alpha = s.coverage * d4NearMask(i, noise) *
                  saturate(noise * -0.899999976 * mat(BluenoiseAlphaMult) + s.alpha);
        s.coverage = 1.0;
        return s;
    }
};

/// `scene_def_gbuff_basic_masking_nearMask` and its alpha-tested variant: the
/// scene's dyed surface without a glow; the alpha (where EnvAlphaInfluence
/// says), the near mask and the dither go into the alpha.
public struct EnvSceneNearMask : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float threshold = d4DitherThreshold(i.position().xy);
        D4Surface s = d4DyedSurface<PropSetsAt7>(i, threshold);
        float alpha = saturate(mat(AlphaScalar) * s.alpha);
        float visible = s.coverage;
        s.emission = threshold <= 0.0 ? 0.00499999989 : 0.0;
        s.alpha = alpha * d4NearMask(i, d4DitherNoise(i.position().xy)) * visible *
                  lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.coverage = 1.0;
        return s;
    }
};
