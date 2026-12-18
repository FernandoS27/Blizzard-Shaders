// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root of the forward pixel programs that write two targets (V5 round 2, fork T,
// `resurrect_trail_soulGlow`): the colour that the pass's blend lays over the scene, and beside
// it the glow alone.

#include "prelude.slangh"

/// A forward graph with a glow: its colour and alpha, and its emission with that alpha.
public interface IVfxForwardGlowGraph
{
    static D4ForwardGlow evaluate(Interpolants i);
}

/// The graph's colour and glow, the pass's alpha test on the colour's alpha.
[shader("fragment")]
public D4ForwardGlow vfx_forward_glow_ps_main<G : IVfxForwardGlowGraph, A : IAlphaTest>(Interpolants i)
{
    D4ForwardGlow o = G.evaluate(i);
    A.apply(o.color.w);
    return o;
}
