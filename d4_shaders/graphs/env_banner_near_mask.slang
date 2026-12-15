// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The banners masked near the camera (`*_vertanim_banner_*_masking_nearMask`):
// the near mask and the dither go into the alpha the test reads.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// `scene_def_gbuff_basic_bluenoise_vertanim_banner_doubleSided_alphatest_masking_nearMask`:
/// the blue-noise banner; its graph takes the dither's coverage twice.
public struct EnvBannerBlueNoiseNearMask : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = EnvBannerBlueNoise<BannerNoisePlain>.evaluate(i);
        float visible = s.coverage;
        s.alpha = visible * visible * d4NearMask(i, d4DitherNoise(i.position().xy)) * s.alpha;
        s.coverage = 1.0;
        return s;
    }

    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        return EnvBannerBlueNoise<BannerNoisePlain>.translucency(s, i);
    }
};

/// `scene_def_gbuff_basic_fuzzy_vertanim_banner_masking_nearMask`: the fuzzy
/// banner on @p S's sets.
public struct EnvSceneFuzzyNearMask<S : IPropSets> : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float threshold = d4DitherThreshold(i.position().xy);
        float visible = d4DitherVisible(i, threshold);
        D4Surface s = d4SceneFuzzyOn<S>(i, threshold, visible);
        s.alpha = s.alpha * d4NearMask(i, d4DitherNoise(i.position().xy)) * visible * s.coverage;
        s.coverage = 1.0;
        return s;
    }
};
