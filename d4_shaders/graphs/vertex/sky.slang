// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex halves of the sky's cards (V5 round 4, fork K) under roots/sky/sky_vs.slang:
// the clouds' wind and the moon's scaled UVs. The dome's and the plain cards' UVs are
// graphs/vertex/env/effect_uvs.slang's EnvUvList.

#include "prelude.slangh"
__include "graphs/vertex/env/scene_uvs";

/// The clouds' (`cloud_2d_dynamic_nofade`, `cloud_2d_blizzcon2019`): the world's wind in view
/// space at TEXCOORD7, transform 0 of uv0 at TEXCOORD8.
public struct SkyCloudWindUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        o.setTexcoord7(float4(mul((float3x3)draw::worldView(), scene::worldWind()), 0.0));
        o.setTexcoord8(float4(uvTransform(0, v.texcoord0().xy), 0.0, 0.0));
    }
};

/// The moon's (`IGC_moon_sky_transparent_glow`): uv0 stretched by the draw's scale as
/// graphs/vertex/env/scene_uvs.slang's BasicUvScaleUvs stretches an instance's (u along the
/// tangent, v along the bitangent), then transform 0, at TEXCOORD7.
public struct SkyMoonUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float3x4 world = draw::world();
        float4 w0 = world[0], w1 = world[1], w2 = world[2];
        float3 scale = float3(sqrt(w0.x * w0.x + w1.x * w1.x + w2.x * w2.x), sqrt(w0.y * w0.y + w1.y * w1.y + w2.y * w2.y),
                              sqrt(w0.z * w0.z + w1.z * w1.z + w2.z * w2.z));
        float3 tangent = v.tangent().xyz;
        float2 uv = v.texcoord0().xy * float2(vertex::dominantScale(tangent, scale),
                                              vertex::dominantScale(cross(v.normal().xyz, tangent), scale));
        o.setTexcoord7(float4(uvTransform(0, uv), 0.0, 0.0));
    }
};
