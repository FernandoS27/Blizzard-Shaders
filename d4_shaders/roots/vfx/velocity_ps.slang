// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root of a later pass that lays a body's motion and no colour (`ps_forward`, layer 17): pass 1
// of `death_damageType_firePseudo_hell`, whose colour pass 0 has laid.

#include "prelude.slangh"

/// The screen velocity as the G-buffer's RT0 holds it (gbuffer::encodeVelocity), and a second
/// target the program declares and never writes.
public struct D4VelocityOnly
{
    public float4 velocity : SV_Target0;
    public float4 unwritten : SV_Target1;
};

/// The velocity of the view's origin, not of the pixel: the pass passes on no view position, and
/// the game's template reads that as zero. A perspective projection has 0 / 0 there, so only the
/// exponents (z) hold a number, the smallest one's.
[shader("fragment")]
public D4VelocityOnly vfx_velocity_ps_main(Interpolants i)
{
    D4VelocityOnly o;
    o.velocity = gbuffer::encodeVelocity(float3(0.0, 0.0, 0.0), i.prevClip());
    return o;
}
