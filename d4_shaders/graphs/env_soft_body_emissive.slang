// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_emissive_vertAnim_vat_soft_body_deformation`: the
// world-dyed surface and a sharpened emissive map, day or night, unexposed.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvPropDyedDayNight<S : IPropSets> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float threshold = ditherThreshold(i.position().xy);
        Surface s = env::dyedSurface<S>(i, threshold);
        float glow = lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), scene::wetness().x) *
                     mat(EnvEmissiveMultiplier) * env::sharpenedMask(sampleMap(tex86, S.set2(i).xy).x);
        s.emission = ditheredGlow(glow, threshold);
        return s;
    }
};
