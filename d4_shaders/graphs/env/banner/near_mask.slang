// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The banners masked near the camera (`*_vertanim_banner_*_masking_nearMask`):
// the near mask and the dither go into the alpha the test reads.

#include "prelude.slangh"
__include "graphs/env/banner/banner";
__include "graphs/env/scene/fuzzy_sets";

/// `scene_def_gbuff_basic_bluenoise_vertanim_banner_doubleSided_alphatest_masking_nearMask`:
/// the blue-noise banner; its graph takes the dither's coverage twice.
public struct EnvBannerBlueNoiseNearMask : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvBannerBlueNoise<BannerNoisePlain>.evaluate(i);
        float visible = s.coverage;
        s.alpha = visible * visible * env::nearMask(i, ditherNoise(i.position().xy)) * s.alpha;
        s.coverage = 1.0;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        return EnvBannerBlueNoise<BannerNoisePlain>.translucency(s, i);
    }
};

/// `scene_def_gbuff_basic_fuzzy_vertanim_banner_masking_nearMask`: the fuzzy
/// banner on @p S's sets.
public struct EnvSceneFuzzyNearMask<S : IPropLayout> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float threshold = ditherThreshold(i.position().xy);
        float visible = ditherVisible(i, threshold);
        Surface s = env::sceneFuzzyOn(S.uvs(i), i, threshold, visible);
        s.alpha = s.alpha * env::nearMask(i, ditherNoise(i.position().xy)) * visible * s.coverage;
        s.coverage = 1.0;
        return s;
    }
};
