// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Roots `vfx_decal` and `vfx_decal_forward` (pixel, V7): `ps_graph_effect_decal`, the box decals.
// The first lays a surface over the G-buffer (the game's layer 15, before the lights), the second
// a colour over the lit scene (its layer 3). Both fade a decal by its box (nodes/vfx/decal.slang)
// after the pass's alpha test.

#include "prelude.slangh"

/// A lit decal's graph.
public interface IVfxDecalGraph
{
    static DecalSurface evaluate(DecalPixel p, Interpolants i);
}

[shader("fragment")]
public D4GBuffer vfx_decal_ps_main<G : IVfxDecalGraph, A : IAlphaTest>(Interpolants i)
{
    DecalPixel p = DecalPixel(i);
    DecalSurface s = G.evaluate(p, i);
    A.apply(s.alpha);
    return decal::write(s, (s.alpha * decal::endFade(p)) * decal::slopeFade(p, s.normal));
}

/// An unlit decal's graph: its colour, and its alpha before the box's fades.
public interface IVfxDecalForwardGraph
{
    static float4 evaluate(DecalPixel p, Interpolants i);
}

[shader("fragment")]
public D4Forward vfx_decal_forward_ps_main<G : IVfxDecalForwardGraph, A : IAlphaTest>(Interpolants i)
{
    DecalPixel p = DecalPixel(i);
    float4 color = G.evaluate(p, i);
    A.apply(color.w);
    D4Forward o;
    o.color = float4(color.xyz, (color.w * decal::endFade(p)) * decal::slopeFade(p, decal::boxNormal(i)));
    return o;
}

// The old decals (`decalParticle_*`, `DEPRECATED_decal_*`) weigh their box's ends in before their
// maps, and float products round by their order: their graphs' alpha has decal::endFade in it.

[shader("fragment")]
public D4GBuffer vfx_decal_ended_ps_main<G : IVfxDecalGraph, A : IAlphaTest>(Interpolants i)
{
    DecalPixel p = DecalPixel(i);
    DecalSurface s = G.evaluate(p, i);
    A.apply(s.alpha);
    return decal::write(s, s.alpha * decal::slopeFade(p, s.normal));
}

[shader("fragment")]
public D4Forward vfx_decal_forward_ended_ps_main<G : IVfxDecalForwardGraph, A : IAlphaTest>(Interpolants i)
{
    DecalPixel p = DecalPixel(i);
    float4 color = G.evaluate(p, i);
    A.apply(color.w);
    D4Forward o;
    o.color = float4(color.xyz, color.w * decal::slopeFade(p, decal::boxNormal(i)));
    return o;
}
