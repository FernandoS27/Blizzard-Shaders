// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The two-layer blends laid over the G-buffer (`*_gsoft_layered_2_*`). The scenery's are the
// opaque graphs unchanged; the props' has no HSV shift and no hit flash.

#include "prelude.slangh"
__include "graphs/env/layered/variants";

/// Layered2PropProgram without the HSV shift.
public struct Layered2SoftPropProgram : IEnvLayered2Program
{
    public static Layered2Layout uvs(Interpolants i) { return Layered2Layout.plain(i); }
};

/// `prop_def_gsoft_layered_2_directional_blend`: EnvLayered2Prop without the HSV shift or the
/// hit flash.
public struct EnvSoftLayered2Prop : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = env::layered2<Layered2SoftPropProgram>(i);
        s.ao = min(s.ao, mat(AOBrightness));
        return s;
    }
};
