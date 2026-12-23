// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The height fields' vertex root (`vs_graph_terrain`; the later distortion passes, fork B): the
// grid raised by its height map (nodes/vertex/height_field.slang), in one draw's world.

#include "prelude.slangh"

/// What a height field passes to its pixels beside its place and its frame.
public interface IHeightFieldGraph
{
    static void vertex(heightfield::Point p, inout Interpolants o);
}

[shader("vertex")]
public Interpolants height_field_vs_main<G : IHeightFieldGraph>(VertexIn v)
{
    heightfield::Point p = heightfield::Point(v.position().xy);
    float4 viewPos = vertex::applyRows(draw::worldView(), p.position);

    Interpolants o;
    o.setPosition(mul(scene::projection(), viewPos));
    o.setTexcoord0(float4(viewPos.xyz, 0.0));
    float3x3 normalMatrix = draw::normalMatrix();
    o.setTexcoord1(float4(normalize(mul(normalMatrix, p.normal)), p.cut));
    o.setTexcoord2(float4(vertex::unitOrZero(mul(normalMatrix, p.tangent)), 1.0));

    G.vertex(p, o);
    return o;
}
