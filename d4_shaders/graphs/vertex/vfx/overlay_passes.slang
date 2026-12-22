// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// What the later colour passes of the spheres, the liquids and the legendary fish add to the
// vertex policies of graphs/vertex/vfx/actor_unique.slang and actor_forward.slang.

#include "prelude.slangh"
__include "graphs/vertex/env/prop_motion";
__include "graphs/vertex/vfx/actor_unique";

/// How the fish's shell breathes: rads a second, rads a unit along the world's x, and how far
/// it stands off the body, over and under its mean.
static const float kFishShellRate = 5.0;
static const float kFishShellTurnsX = 3.0;
static const float kFishShellSwing = 0.05;
static const float kFishShellOffset = 0.1;

/// `prop_def_gbuff_legendaryFish`' glitter: a shell off the body, breathing in a wave along the
/// world's x.
public struct VertexFishShell : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float worldX = vertex::applyRow(draw::world()[0], position);
        float reach = sin(scene::time() * kFishShellRate + worldX * kFishShellTurnsX) * kFishShellSwing + kFishShellOffset;
        position = reach * normal + position;
    }
};

/// The distortion spheres' colour: Fresnel Color Power with no slope.
public struct VfxFresnelColorPower : IVfxVertexFresnel
{
    public static float4 value(float facing)
    {
        return float4(invertBy(saturate(powExp2(facing, mat(FresnelColorPower))), mat(FresnelInverse)), 0.0, 0.0, 0.0);
    }
};

/// `actor_postDist_liquidReflection_vertAnim`: at TEXCOORD8 the simulated point's xy over the
/// farther of the bounds' corners, which its noise is laid on.
public struct VfxSimulationPlanarRaw : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        float3 position, normal;
        SimulationPoseHeld.pose(v, position, normal);
        float reach = max(abs(length(actor::boundsMin().xyz)), abs(length(actor::boundsMax().xyz)));
        o.setTexcoord8(float4(position.xy / reach, 0.0, 0.0));
    }
};
