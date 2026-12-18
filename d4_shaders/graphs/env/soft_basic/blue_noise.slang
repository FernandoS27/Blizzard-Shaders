// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The props' soft blue-noise surface (`prop_def_gsoft_basic_bluenoise_alphatest_doublesided`):
// the scenes' blue-noise surface, its alpha faded by the soft edge.

#include "prelude.slangh"
__include "graphs/env/scene/blue_noise";

/// EnvBlueNoiseDyed<BlueNoisePlain> with the soft edge on the alpha it tests and blends by.
public struct EnvSoftBlueNoise : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvBlueNoiseDyed<BlueNoisePlain>.evaluate(i);
        s.alpha = s.alpha * env::softEdge(i);
        return s;
    }
};
