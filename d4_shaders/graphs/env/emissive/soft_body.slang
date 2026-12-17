// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_emissive_vertAnim_vat_soft_body_deformation`: the
// world-dyed surface and a sharpened emissive map, day or night, unexposed.

#include "prelude.slangh"

public struct EnvPropDyedDayNight<S : IPropLayout> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float threshold = ditherThreshold(i.position().xy);
        Surface s = env::standardSurface(S.uvs(i), i, threshold);
        float glow = dayNightEmissive() *
                     mat(EnvEmissiveMultiplier) * env::sharpenedMask(sampleMap(emissiveMaskMap, S.uvs(i).emissive).x);
        s.emission = ditheredGlow(glow, threshold);
        return s;
    }
};
