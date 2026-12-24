// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root of what is drawn into the water's ripple field (`ps_forward`, layer 5): the one 8-bit
// height a frame starts empty and the water of layer 18 then reads (scene::rippleField).

#include "prelude.slangh"

/// A ripple's height on the field, 0..1.
public interface IRippleGraph
{
    static float height(Interpolants i);
}

/// The vertex's light (1, as a ripple is unlit) for the pass to add by the height, the pass's
/// alpha test on the height.
[shader("fragment")]
public D4Forward ripple_ps_main<G : IRippleGraph, A : IAlphaTest>(Interpolants i)
{
    D4Forward o;
    o.color = float4(i.texcoord4().x, 0.0, 0.0, G.height(i));
    A.apply(o.color.w);
    return o;
}
