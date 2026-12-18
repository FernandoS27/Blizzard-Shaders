// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Roots `vfx_actor_blend` (vertex) for the moved and unskinned model surfaces (V5 round 3,
// fork V1): roots/vfx/actor_blend_vs.slang's skinned vertex moved by a vertex animation (the
// `_vertexAnim_skinEnabled` forms), and the unskinned one posed as object_pose_vs's
// (`store_..._vertexAnim_01`, the DEPRECATED `_vertexAnimation` forms), each with the forward
// interpolants of its world position (vfx::blendVertexTail).

#include "prelude.slangh"

/// A skinned surface moved by A: objectVs's pose, matrices and fade, without last frame's.
[shader("vertex")]
public Interpolants actor_blend_anim_vs_main<G : vertex::IGraph, A : vertex::IAnim>(VertexIn v)
{
    float4 pos = v.position();
    float3x4 skin = vertex::blendBones(gBones, v.blendIndices(), v.blendWeight());
    float3 p = mul(skin, pos);
    float3 n = mul((float3x3)skin, v.normal().xyz);
    A.displace(v, false, p, n);
    float4 viewPos = vertex::applyRows(draw::worldView(), p);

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

/// An unskinned surface posed by P: object_pose_vs's pose, matrices and fade, without last frame's.
[shader("vertex")]
public Interpolants actor_blend_pose_vs_main<G : vertex::IGraph, P : vertex::IObjectPose>(VertexIn v)
{
    float3 p, n;
    P.pose(v, p, n);
    float4 viewPos = vertex::applyRows(draw::worldView(), p);

    Interpolants o;
    o.setPosition(mul(scene::projection(), viewPos));
    o.setTexcoord0(float4(viewPos.xyz, 0.0));
    float3x3 normalMatrix = draw::normalMatrix();
    o.setTexcoord1(float4(normalize(mul(normalMatrix, n)), 0.0));
    o.setTexcoord2(P.tangent(v, normalMatrix));
    vfx::blendVertexTail(o, viewPos);
    vertex::setFade(o, draw::fade());

    G.vertex(v, o);
    return o;
}
