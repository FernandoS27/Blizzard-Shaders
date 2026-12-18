// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root `gbuffer_blend` (pixel): the surfaces the game lays over the opaque G-buffer before
// its lights, layer 22's soft ones (`*_gsoft_*`) and layer 18's water (`*_gwatr_*`). The
// G-buffer's template with one alpha in every target's w (interfaces/blend_alpha.slang).

#include "prelude.slangh"

[shader("fragment")]
public D4GBuffer gbuffer_blend_ps_main<G : IGraph, A : IAlphaTest, F : IFacing, B : IBlendAlpha>(Interpolants i)
{
    Surface s = G.evaluate(i);
    D4GBuffer o = gbuffer::writeGBuffer<A, F>(s, i);
    float alpha = B.alpha(s, i);
    o.rt0.w = alpha;
    o.rt1.w = alpha;
    o.rt2.w = alpha;
    o.rt3.w = alpha;
    return o;
}
