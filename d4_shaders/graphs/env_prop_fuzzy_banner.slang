// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_fuzzy_vertanim_banner`: the scene's fuzzy banner with
// the props' hit flash.

implementing d4_shaders;
using namespace diablo4;

public struct EnvPropFuzzySets<S : IPropSets> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float threshold = ditherThreshold(i.position().xy);
        Surface s = env::sceneFuzzyOn<S>(i, threshold, ditherVisible(i, threshold));
        env::propHitFlashOn(s, i);
        return s;
    }
};
