// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// What a forward program writes: the transparent particles, trails, ropes and
// model surfaces, one colour that the pass's blend lays over the scene.

#include "prelude.slangh"

public struct D4Forward
{
    public float4 color : SV_Target0;
};

/// A forward program that lays its glow beside its colour (`resurrect_trail_soulGlow`): the
/// emission alone, with the colour's alpha, in a second target [inferred: the pass's glow].
public struct D4ForwardGlow
{
    public float4 color : SV_Target0;
    public float4 glow : SV_Target1;
};

/// A forward program drawn on the opaque layer (`vfx_actor_opaque_uber_unlit_*`): its colour,
/// and the screen velocity the G-buffer's RT0 holds (gbuffer::encodeVelocity).
public struct D4ForwardVelocity
{
    public float4 color : SV_Target0;
    public float4 velocity : SV_Target1;
};
