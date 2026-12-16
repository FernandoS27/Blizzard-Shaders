// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The rope and trail vertex root: the strip's vertices are built in object space,
// one draw each, with no bones and no fade; the object's matrices come from
// CBCommon as the object root's do.

implementing d4_shaders;
using namespace diablo4;

[shader("vertex")]
public Interpolants vfx_rope_vs_main<G : vertex::IGraph>(VertexIn v)
{
    float3 p = v.position().xyz;
    float4x4 worldView = draw::worldView();
    float4 viewPos = float4(vertex::applyRow(worldView[0], p), vertex::applyRow(worldView[1], p), vertex::applyRow(worldView[2], p),
                            vertex::applyRow(worldView[3], p));

    Interpolants o;
    o.setPosition(mul(scene::projection(), viewPos));
    o.setTexcoord0(float4(viewPos.xyz, 0.0));
    float3x3 normalMatrix = draw::normalMatrix();
    o.setTexcoord1(float4(normalize(mul(normalMatrix, v.normal().xyz)), 0.0));
    o.setTexcoord2(vertex::tangentOut(mul(normalMatrix, v.tangent().xyz), v.tangent().w));
    float4x4 prevWorldView = draw::prevWorldView();
    o.setTexcoord4(vertex::prevClip(float3(vertex::applyRow(prevWorldView[0], p), vertex::applyRow(prevWorldView[1], p),
                                     vertex::applyRow(prevWorldView[2], p))));

    G.vertex(v, o);
    return o;
}
