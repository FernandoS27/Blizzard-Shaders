// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex program of a material that draws nothing (V5 round 3, fork V5): `Axe Bad Data`,
// the placeholder for a material whose data was bad, reads no stream and puts every vertex at
// the clip origin.

#include "prelude.slangh"

[shader("vertex")]
public Interpolants vfx_nothing_vs_main(VertexIn v)
{
    Interpolants o;
    o.setPosition(float4(0.0, 0.0, 0.0, 1.0));
    return o;
}
