// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The `*_masking_nearMask` surfaces: the world-dyed surface, dithered away
// where it comes close to the camera.

#include "prelude.slangh"

/// `prop_def_gbuff_basic_bluenoise_alphatest_masking_nearMask` and its
/// two-sided variant: the props' dyed surface and glow; the near mask and the
/// dither go into the alpha, which the blue noise eats.
public struct EnvPropBlueNoiseNearMask : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float threshold = ditherThreshold(i.position().xy);
        float noise = ditherNoise(i.position().xy);
        env::Uvs uv = PropLayoutAt7.uvs(i);
        Surface s = env::standardSurface(uv, i, threshold);
        s.emission = env::propGlow(uv.emissive, threshold);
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
        Surface s = env::standardSurface(PropLayoutAt7.uvs(i), i, threshold);
        float alpha = saturate(mat(AlphaScalar) * s.alpha);
        float visible = s.coverage;
        s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
        s.alpha = alpha * env::nearMask(i, ditherNoise(i.position().xy)) * visible *
                  lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.coverage = 1.0;
        return s;
    }
};
