// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root `vfx_decal` (vertex, V7): `vs_graph_effect_decal`, a decal's box. The instance's rows place
// it (TEXCOORD5..7 its world, 9..11 that world's inverse, whose columns carry the normals), and
// it hands the pixel half its frame in view space: its z the normal, its y the tangent.

#include "prelude.slangh"

/// What else a decal's pixel half reads of its box: the rows its world-space maps are turned by.
public interface IVfxDecalFrame
{
    static void vertex(VertexIn v, inout Interpolants o);
}

public struct VfxDecalFrameNone : IVfxDecalFrame
{
    public static void vertex(VertexIn v, inout Interpolants o) {}
};

[shader("vertex")]
public Interpolants vfx_decal_vs_main<F : IVfxDecalFrame>(VertexIn v)
{
    float4x4 world = float4x4(v.texcoord5(), v.texcoord6(), v.texcoord7(), float4(0.0, 0.0, 0.0, 1.0));
    float4 viewPos = mul(mul(scene::view(), world), v.position());
    // World to view turns a direction by the inverse view's transpose.
    float3x3 viewFromWorld = transpose((float3x3)scene::inverseView());
    float3 outward = float3(v.texcoord9().z, v.texcoord10().z, v.texcoord11().z);
    float3 along = float3(v.texcoord9().y, v.texcoord10().y, v.texcoord11().y);

    Interpolants o;
    o.setPosition(mul(scene::projection(), viewPos));
    o.setTexcoord0(float4(normalize(mul(viewFromWorld, outward)), 0.0));
    o.setTexcoord1(float4(normalize(mul(viewFromWorld, along)), 1.0));
    F.vertex(v, o);
    return o;
}
