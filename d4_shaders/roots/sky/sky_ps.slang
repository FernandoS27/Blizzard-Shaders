// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root of the sky's pixel programs (V5 round 4, fork K: layer 2, drawn in the lit stage): the
// graph's colour split between the first target and the third by the sky's emission share,
// the screen velocity between them. No sky program tests its alpha or reads the depth.

#include "prelude.slangh"

/// A sky graph: its colour and alpha.
public interface ISkyGraph
{
    static float4 evaluate(Interpolants i);
}

/// A sky graph that glows: its colour and alpha, and the glow in its colour, which the third
/// target takes whole.
public interface ISkyGlowGraph
{
    static float4 evaluate(Interpolants i, out float3 glow);
}

namespace diablo4::sky
{
/// The targets of colour @p c: the share apart in the third, the rest in the first.
D4Sky split(Interpolants i, float4 c)
{
    float share = scene::skyEmissionShare();
    D4Sky o;
    o.color = float4((1.0 - share) * c.xyz, c.w);
    o.velocity = gbuffer::encodeVelocity(i.viewPosition(), i.prevClip());
    o.emission = float4(share * c.xyz, 1.0);
    return o;
}
} // namespace diablo4::sky

[shader("fragment")]
public D4Sky sky_ps_main<G : ISkyGraph>(Interpolants i)
{
    return sky::split(i, G.evaluate(i));
}

/// The glowing skies': the glow added to the third target's share.
[shader("fragment")]
public D4Sky sky_glow_ps_main<G : ISkyGlowGraph>(Interpolants i)
{
    float3 glow;
    float4 c = G.evaluate(i, glow);
    D4Sky o = sky::split(i, c);
    o.emission.xyz = o.emission.xyz + glow;
    return o;
}
