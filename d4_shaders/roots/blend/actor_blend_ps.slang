// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root `actor_blend` (pixel): the characters' surfaces the game lays over the opaque G-buffer
// on layer 22 (`hero_gsoft_*`, `item_gsoft`, `mount_gsoft*`, the soft monsters). The
// character template (roots/actor/actor_ps.slang) with one alpha in every target's w, as
// gbuffer_blend_ps.slang is the environment's: a character graph hands back
// actor::Surface, which IBlendAlpha's policies do not take.

#include "prelude.slangh"

/// How much of a character surface laid over the G-buffer covers it.
public interface IActorBlendAlpha
{
    static float alpha(actor::Surface s, Interpolants i);
}

/// The environment's soft edge (BlendSoftEdge's) times the graph's alpha.
public struct ActorBlendSoftEdge : IActorBlendAlpha
{
    public static float alpha(actor::Surface s, Interpolants i) { return env::softEdge(i) * s.alpha; }
};

/// The depth gap's fade over Alpha Soft Distance (no power) times the graph's alpha.
public struct ActorBlendSoftFade : IActorBlendAlpha
{
    public static float alpha(actor::Surface s, Interpolants i)
    {
        return forward::softFade(forward::depthGap(i.viewPosition().z, i.position().xy), mat(AlphaSoftDistance)) *
               s.alpha;
    }
};

[shader("fragment")]
public D4GBuffer actor_blend_ps_main<G : actor::IGraph, A : IAlphaTest, F : IFacing, V : IClipVolume,
                                     B : IActorBlendAlpha>(Interpolants i)
{
    actor::Surface s = G.evaluate(i);
    // The alpha test cuts the blended alpha.
    s.alpha = B.alpha(s, i);
    actor::applyTests<A, V>(s, i);
    D4GBuffer o = actor::gBufferTargets<F>(s, i, 0.0);
    o.rt0.w = s.alpha;
    o.rt1.w = s.alpha;
    o.rt2.w = s.alpha;
    o.rt3.w = s.alpha;
    return o;
}
