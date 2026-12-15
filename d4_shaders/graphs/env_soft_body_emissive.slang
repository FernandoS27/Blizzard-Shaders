// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_emissive_vertAnim_vat_soft_body_deformation`: the
// world-dyed surface and a sharpened emissive map, day or night, unexposed.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvPropDyedDayNight<S : IPropSets> : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float threshold = d4DitherThreshold(i.position().xy);
        D4Surface s = d4DyedSurface<S>(i, threshold);
        float glow = lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), d4Wetness().x) *
                     mat(EnvEmissiveMultiplier) * d4SharpenedMask(d4Sample(tex86, S.set2(i).xy).x);
        s.emission = glow > 0.00499999989 ? glow : (glow * 200.0 >= threshold ? 0.00499999989 : 0.0);
        return s;
    }
};
