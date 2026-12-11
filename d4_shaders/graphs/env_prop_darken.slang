// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The soft-body props' variants: `prop_def_gbuff_basic_darken`, whose
// occlusion AO Brightness caps, and the `_noAnim` soft body, whose hit-flash
// rim takes the normal through the tangent frame twice.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvPropDarken<S : IPropSets> : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = EnvPropDyed<S>.evaluate(i);
        s.ao = min(s.ao, mat(AOBrightness));
        d4PropHitFlashOn(s, i);
        return s;
    }
};

public struct EnvPropDyedFlashTwice<S : IPropSets> : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = EnvPropDyed<S>.evaluate(i);
        d4PropHitFlashWith(s, d4TangentToView(d4TangentToView(s.normal, i), i), i);
        return s;
    }
};
