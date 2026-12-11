// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The rope and trail vertex root: the strip's vertices are built in object space,
// one draw each, with no bones and no fade; the object's matrices come from
// CBCommon as the object root's do.

implementing d4_shaders;

[shader("vertex")]
public D4Interpolants vfx_rope_vs_main<G : ID4VertexGraph>(D4VertexIn v)
{
    float3 p = v.position().xyz;
    float4x4 worldView = d4WorldView();
    float4 viewPos = float4(d4ApplyRow(worldView[0], p), d4ApplyRow(worldView[1], p), d4ApplyRow(worldView[2], p),
                            d4ApplyRow(worldView[3], p));

    D4Interpolants o;
    o.setPosition(mul(d4Projection(), viewPos));
    o.setTexcoord0(float4(viewPos.xyz, 0.0));
    float3x3 normalMatrix = d4NormalMatrix();
    o.setTexcoord1(float4(normalize(mul(normalMatrix, v.normal().xyz)), 0.0));
    o.setTexcoord2(d4TangentOut(mul(normalMatrix, v.tangent().xyz), v.tangent().w));
    float4x4 prevWorldView = d4PrevWorldView();
    o.setTexcoord4(d4PrevClip(float3(d4ApplyRow(prevWorldView[0], p), d4ApplyRow(prevWorldView[1], p),
                                     d4ApplyRow(prevWorldView[2], p))));

    G.vertex(v, o);
    return o;
}
