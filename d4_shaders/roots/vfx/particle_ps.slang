// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root of the VFX uber's forward pixel programs (`ps_forward`): its particles and trails,
// one colour and alpha that the pass's blend lays over the scene.

#include "prelude.slangh"

/// A forward graph: the colour and alpha it lays over the scene.
public interface IVfxForwardGraph
{
    static float4 evaluate(Interpolants i);
}

/// The graph's colour, the pass's alpha test on its alpha.
[shader("fragment")]
public D4Forward vfx_forward_ps_main<G : IVfxForwardGraph, A : IAlphaTest>(Interpolants i)
{
    D4Forward o;
    o.color = G.evaluate(i);
    A.apply(o.color.w);
    return o;
}
