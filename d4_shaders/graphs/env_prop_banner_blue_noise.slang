// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_bluenoise_vertanim_banner_doublesided_alphatest`: the
// world-dyed prop surface one set up (the banner's own interpolant), its glow
// optionally divided by the exposure, the hit flash, and an alpha the blue
// noise eats into.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvPropBannerBlueNoise : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float threshold = ditherThreshold(i.position().xy);
        Surface s = env::dyedSurface<PropSetsAt8>(i, threshold);
        float glow = env::propGlow(PropSetsAt8.set2(i).xy, threshold);
        s.emission = mat(ENVEmissiveExposureCompensation) > 0.5 ? env::unexposed(glow) : glow;
        s.alpha = saturate(blueNoiseAlphaCut(ditherNoise(i.position().xy)) + s.alpha);
        env::propHitFlashOn(s, i);
        return s;
    }
};
