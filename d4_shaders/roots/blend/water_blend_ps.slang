// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root `water_blend` (pixel): layer 18's water (`*_gwatr_*`, the actor, IGC and VFX water)
// whose graph builds its normal in view space: gbuffer_blend_ps.slang's template (one alpha in
// every target's w) over writeGBufferPacked, as env_view_ps_main is the G-buffer's. Every
// layer-18 program encodes RT1.xy as the decal template does (DecalFacingNone, fork S1's
// graphs/env/soft_basic/decal_facing.slang).

#include "prelude.slangh"

/// The blend's alpha as the graph computed it (Surface.alpha, which A's test reads too).
public struct BlendGraphAlpha : IBlendAlpha
{
    public static float alpha(Surface s, Interpolants i) { return s.alpha; }
};

/// A surface that covers what is under it: every w lane 1.
public struct BlendWhole : IBlendAlpha
{
    public static float alpha(Surface s, Interpolants i) { return 1.0; }
};

[shader("fragment")]
public D4GBuffer water_blend_ps_main<G : IViewGraph, A : IAlphaTest, F : IFacing, B : IBlendAlpha>(Interpolants i)
{
    Surface s = G.evaluate(i);
    D4GBuffer o = gbuffer::writeGBufferPacked<A, F>(s, s.normal, s.metal, i);
    float alpha = B.alpha(s, i);
    o.rt0.w = alpha;
    o.rt1.w = alpha;
    o.rt2.w = alpha;
    o.rt3.w = alpha;
    return o;
}
