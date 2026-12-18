// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root `vfx_particle_gbuffer` (pixel, `ps_gbuffer_particle`, V4): the template the
// G-buffer's particles share, `ps_graph_effect_gbuffer`. Its tail is the G-buffer's
// without motion, and the vertex hands it the normal in view space.

#include "prelude.slangh"

/// A G-buffer particle's graph: its surface, the normal in view space (unnormalised).
public interface IVfxParticleGBufferGraph
{
    static Surface evaluate(Interpolants i);
}

[shader("fragment")]
public D4GBuffer vfx_particle_gbuffer_ps_main<G : IVfxParticleGBufferGraph, A : IAlphaTest, F : IFacing>(
    Interpolants i)
{
    return gbuffer::writeEffectGBuffer<A, F>(G.evaluate(i), i);
}
