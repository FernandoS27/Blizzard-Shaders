// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root `vfx_decal_surface` (pixel, V7): the decals that are meshes of their own, the trails that
// lie on the ground and the scene's laid meshes. They blend over the G-buffer as the box decals
// do (roots/vfx/decal_ps.slang), but carry their data at their vertices, write their motion and
// have no box to fade by.

#include "prelude.slangh"

/// A mesh decal's graph.
public interface IVfxDecalSurfaceGraph
{
    static DecalSurface evaluate(Interpolants i);
}

[shader("fragment")]
public D4GBuffer vfx_decal_surface_ps_main<G : IVfxDecalSurfaceGraph, A : IAlphaTest>(Interpolants i)
{
    DecalSurface s = G.evaluate(i);
    A.apply(s.alpha);
    D4GBuffer o = decal::write(s, s.alpha);
    o.rt0 = float4(gbuffer::encodeVelocity(i.viewPosition(), i.prevClip()).xyz, s.alpha);
    return o;
}
