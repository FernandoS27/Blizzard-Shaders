// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root of the effects that move the finished scene instead of covering it (`ps_forward`): layer
// 4's distortion and layer 23's motion blur. They draw into a target of their own, which
// roots/frame/distortion_ps.slang and motion_blur_ps.slang then apply to the scene.

#include "prelude.slangh"

/// A screen vector and how much of it the surface lays over the target's (the pass blends by w):
/// xy the scene's offset for a distortion, its velocity for a blur. The target keeps no z.
public interface IScreenVectorGraph
{
    static float4 evaluate(Interpolants i);
}

/// The graph's vector, the pass's alpha test on its coverage.
[shader("fragment")]
public D4Forward screen_vector_ps_main<G : IScreenVectorGraph, A : IAlphaTest>(Interpolants i)
{
    D4Forward o;
    o.color = G.evaluate(i);
    A.apply(o.color.w);
    return o;
}
