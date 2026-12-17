// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_masking_nearMask`: the props' dyed surface, glow and
// hit flash; the near mask and the dither go into the alpha.

#include "prelude.slangh"
__include "graphs/env/prop/darken";

public struct EnvPropNearMask : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvPropDyedFlashTwice<PropLayoutAt7>.evaluate(i);
        s.alpha = env::nearMask(i, ditherNoise(i.position().xy)) * s.alpha * s.coverage;
        s.coverage = 1.0;
        return s;
    }
};
