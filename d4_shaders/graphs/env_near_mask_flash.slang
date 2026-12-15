// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_masking_nearMask`: the props' dyed surface, glow and
// hit flash; the near mask and the dither go into the alpha.

implementing d4_shaders;

public struct EnvPropNearMask : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = EnvPropDyedFlashTwice<PropSetsAt7>.evaluate(i);
        s.alpha = d4NearMask(i, d4DitherNoise(i.position().xy)) * s.alpha * s.coverage;
        s.coverage = 1.0;
        return s;
    }
};
