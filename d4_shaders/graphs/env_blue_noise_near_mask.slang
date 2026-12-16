// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_bluenoise_alphatest_masking_nearMask`: EnvSceneNearMask's
// surface, its alpha also eaten by the blue noise.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvSceneBlueNoiseNearMask : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float noise = ditherNoise(i.position().xy);
        float threshold = ditherThreshold(i.position().xy);
        Surface s = env::dyedSurface<PropSetsAt7>(i, threshold);
        float alpha = saturate(mat(AlphaScalar) * s.alpha);
        float visible = s.coverage;
        s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
        s.alpha = visible * env::nearMask(i, noise) * lerp(visible, visible * alpha, mat(EnvAlphaInfluence)) *
                  saturate(blueNoiseAlphaCut(noise) + alpha);
        s.coverage = 1.0;
        return s;
    }
};
