// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root of the forward pixel programs drawn on the opaque layer (V5 round 3, fork B,
// `vfx_actor_opaque_uber_unlit_*`): a forward graph's colour, and beside it the screen
// velocity, as the G-buffer writes it.

#include "prelude.slangh"

/// The graph's colour and the pixel's velocity, the pass's alpha test on the colour's alpha.
[shader("fragment")]
public D4ForwardVelocity vfx_forward_velocity_ps_main<G : IVfxForwardGraph, A : IAlphaTest>(Interpolants i)
{
    D4ForwardVelocity o;
    o.color = G.evaluate(i);
    o.velocity = gbuffer::encodeVelocity(i.viewPosition(), i.prevClip());
    A.apply(o.color.w);
    return o;
}
