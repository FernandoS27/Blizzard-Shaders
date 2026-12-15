// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_bluenoise_alphatest_masking_nearMask`: EnvSceneNearMask's
// surface, its alpha also eaten by the blue noise.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvSceneBlueNoiseNearMask : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float noise = d4DitherNoise(i.position().xy);
        float threshold = d4DitherThreshold(i.position().xy);
        D4Surface s = d4DyedSurface<PropSetsAt7>(i, threshold);
        float alpha = saturate(mat(AlphaScalar) * s.alpha);
        float visible = s.coverage;
        s.emission = threshold <= 0.0 ? 0.00499999989 : 0.0;
        s.alpha = visible * d4NearMask(i, noise) * lerp(visible, visible * alpha, mat(EnvAlphaInfluence)) *
                  saturate(noise * -0.899999976 * mat(BluenoiseAlphaMult) + alpha);
        s.coverage = 1.0;
        return s;
    }
};
