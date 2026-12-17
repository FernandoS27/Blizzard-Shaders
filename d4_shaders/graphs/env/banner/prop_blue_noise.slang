// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_bluenoise_vertanim_banner_doublesided_alphatest`: the
// world-dyed prop surface one set up (the banner's own interpolant), its glow
// optionally divided by the exposure, the hit flash, and an alpha the blue
// noise eats into.

#include "prelude.slangh"

public struct EnvPropBannerBlueNoise : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float threshold = ditherThreshold(i.position().xy);
        env::Uvs uv = PropLayoutAt8.uvs(i);
        Surface s = env::standardSurface(uv, i, threshold);
        float glow = env::propGlow(uv.emissive, threshold);
        s.emission = matOn(ENVEmissiveExposureCompensation) ? unexposed(glow) : glow;
        s.alpha = saturate(blueNoiseAlphaCut(ditherNoise(i.position().xy)) + s.alpha);
        env::propHitFlashOn(s, i);
        return s;
    }
};
