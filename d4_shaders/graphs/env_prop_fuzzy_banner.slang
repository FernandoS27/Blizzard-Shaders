// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_fuzzy_vertanim_banner`: the scene's fuzzy banner with
// the props' hit flash.

implementing d4_shaders;

public struct EnvPropFuzzySets<S : IPropSets> : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float threshold = d4DitherThreshold(i.position().xy);
        D4Surface s = d4SceneFuzzyOn<S>(i, threshold, d4DitherVisible(i, threshold));
        d4PropHitFlashOn(s, i);
        return s;
    }
};
