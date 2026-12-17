// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_vertanim_pulse_proximity`: EnvPropDyed's surface; the
// vertex's proximity fade (TEXCOORD10.x) dithers the alpha the test reads.

#include "prelude.slangh"
__include "graphs/env/prop/variants";

/// The proximity fade the vertex program writes.
struct ProximityLayout
{
    static float fade(Interpolants i) { return i.texcoord10().x; }
}

public struct EnvPropDyedProximity<S : IPropLayout> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvPropDyed<S>.evaluate(i);
        s.alpha = (ProximityLayout.fade(i) >= ditherThreshold(i.position().xy) ? 1.0 : 0.0) * s.alpha;
        return s;
    }
};
