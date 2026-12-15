// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_vertanim_pulse_proximity`: EnvPropDyed's surface; the
// vertex's proximity fade (TEXCOORD10.x) dithers the alpha the test reads.

implementing d4_shaders;

public struct EnvPropDyedProximity<S : IPropSets> : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = EnvPropDyed<S>.evaluate(i);
        s.alpha = (i.texcoord10().x >= d4DitherThreshold(i.position().xy) ? 1.0 : 0.0) * s.alpha;
        return s;
    }
};
