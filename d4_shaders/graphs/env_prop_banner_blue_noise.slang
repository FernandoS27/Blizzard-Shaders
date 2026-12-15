// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_bluenoise_vertanim_banner_doublesided_alphatest`: the
// world-dyed prop surface one set up (the banner's own interpolant), its glow
// optionally divided by the exposure, the hit flash, and an alpha the blue
// noise eats into.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvPropBannerBlueNoise : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float threshold = d4DitherThreshold(i.position().xy);
        D4Surface s = d4DyedSurface<PropSetsAt8>(i, threshold);
        float glow = d4PropGlow(PropSetsAt8.set2(i).xy, threshold);
        s.emission = mat(ENVEmissiveExposureCompensation) > 0.5 ? d4Unexposed(glow) : glow;
        s.alpha = saturate(d4DitherNoise(i.position().xy) * -0.899999976 * mat(BluenoiseAlphaMult) + s.alpha);
        d4PropHitFlashOn(s, i);
        return s;
    }
};
