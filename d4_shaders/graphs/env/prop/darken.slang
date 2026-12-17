// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The soft-body props' variants: `prop_def_gbuff_basic_darken`, whose
// occlusion AO Brightness caps, and the `_noAnim` soft body, whose hit-flash
// rim takes the normal through the tangent frame twice.

#include "prelude.slangh"
__include "graphs/env/prop/variants";

public struct EnvPropDarken<S : IPropLayout> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvPropDyed<S>.evaluate(i);
        s.ao = min(s.ao, mat(AOBrightness));
        env::propHitFlashOn(s, i);
        return s;
    }
};

public struct EnvPropDyedFlashTwice<S : IPropLayout> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvPropDyed<S>.evaluate(i);
        env::propHitFlashWith(s, tangentToView(tangentToView(s.normal, i), i), i);
        return s;
    }
};
