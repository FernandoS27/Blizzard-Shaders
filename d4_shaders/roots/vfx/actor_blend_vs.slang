// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root `vfx_actor_blend` (vertex): the model surfaces an effect blends over the scene
// (V3, fork S). The object and instanced roots' vertex without last frame's clip position,
// then the forward interpolants of its world position (vfx::blendVertexTail).

#include "prelude.slangh"

/// A skinned surface: objectVs's pose, matrices and fade.
[shader("vertex")]
public Interpolants actor_blend_vs_main<G : vertex::IGraph>(VertexIn v)
{
    float4 pos = v.position();
    float3x4 skin = vertex::blendBones(gBones, v.blendIndices(), v.blendWeight());
    float3 p = mul(skin, pos);
    float3 n = mul((float3x3)skin, v.normal().xyz);
    float4x4 worldView = draw::worldView();
    float4 viewPos = float4(vertex::applyRow(worldView[0], p), vertex::applyRow(worldView[1], p),
                            vertex::applyRow(worldView[2], p), vertex::applyRow(worldView[3], p));

    Interpolants o;
    o.setPosition(mul(scene::projection(), viewPos));
    o.setTexcoord0(float4(viewPos.xyz, 0.0));
    float3x3 normalMatrix = draw::normalMatrix();
    o.setTexcoord1(float4(normalize(mul(normalMatrix, n)), 0.0));
    o.setTexcoord2(vertex::tangentOut(mul(normalMatrix, mul((float3x3)skin, v.tangent().xyz)), v.tangent().w));
    vfx::blendVertexTail(o, viewPos);
    vertex::setFade(o, draw::fade());

    G.vertex(v, o);
    return o;
}

/// An instanced surface (world rows at TEXCOORD5..7, the fade at 17), moved by A: instancedVs's
/// pose, with view · world's own rows as the normals' frame.
[shader("vertex")]
public Interpolants actor_blend_instanced_vs_main<G : vertex::IGraph, A : vertex::IAnim>(VertexIn v)
{
    float3 p = v.position().xyz;
    float3 n = v.normal().xyz;
    A.displace(v, false, p, n);
    float4x4 view = scene::view();
    float4 w0 = v.texcoord5(), w1 = v.texcoord6(), w2 = v.texcoord7();
    float4 m0 = vertex::composeRow(view[0], w0, w1, w2), m1 = vertex::composeRow(view[1], w0, w1, w2),
           m2 = vertex::composeRow(view[2], w0, w1, w2), m3 = vertex::composeRow(view[3], w0, w1, w2);
    float4 viewPos = float4(vertex::applyRow(m0, p), vertex::applyRow(m1, p), vertex::applyRow(m2, p), vertex::applyRow(m3, p));

    Interpolants o;
    o.setPosition(mul(scene::projection(), viewPos));
    o.setTexcoord0(float4(viewPos.xyz, 0.0));
    float3x3 frame = float3x3(m0.xyz, m1.xyz, m2.xyz);
    o.setTexcoord1(float4(normalize(mul(frame, n)), 0.0));
    o.setTexcoord2(vertex::tangentOut(mul(frame, v.tangent().xyz), v.tangent().w));
    vfx::blendVertexTail(o, viewPos);
    vertex::setFade(o, FadeFloored.fade(v.texcoord17()));

    G.vertex(v, o);
    return o;
}
