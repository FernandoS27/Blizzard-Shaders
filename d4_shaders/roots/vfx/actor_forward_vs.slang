// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root `vfx_actor_blend` (vertex) for the instanced forward surfaces with a normal matrix of
// their own (V5 round 3, fork V3): roots/vfx/actor_blend_vs.slang's instanced vertex with the
// normals' frame a policy, as roots/environment/instanced_vs.slang's.

#include "prelude.slangh"

/// An instanced surface (world rows at TEXCOORD5..7, the fade at 17), moved by A, its normals
/// and tangent through F's frame (the fog actors': the instance's own, TEXCOORD13..15).
[shader("vertex")]
public Interpolants actor_blend_instanced_frame_vs_main<G : vertex::IGraph, F : vertex::INormalFrame, A : vertex::IAnim>(
    VertexIn v)
{
    float3 p = v.position().xyz;
    float3 n = v.normal().xyz;
    A.displace(v, false, p, n);
    float4x4 view = scene::view();
    float4 w0 = v.texcoord5(), w1 = v.texcoord6(), w2 = v.texcoord7();
    float4 m0 = vertex::composeRow(view[0], w0, w1, w2), m1 = vertex::composeRow(view[1], w0, w1, w2),
           m2 = vertex::composeRow(view[2], w0, w1, w2), m3 = vertex::composeRow(view[3], w0, w1, w2);
    float4 viewPos = vertex::applyRows(float4x4(m0, m1, m2, m3), p);

    Interpolants o;
    o.setPosition(mul(scene::projection(), viewPos));
    o.setTexcoord0(float4(viewPos.xyz, 0.0));
    float3x3 toView = F.frame(v, float3x3(m0.xyz, m1.xyz, m2.xyz));
    o.setTexcoord1(float4(normalize(mul(toView, n)), 0.0));
    o.setTexcoord2(vertex::tangentOut(mul(toView, v.tangent().xyz), v.tangent().w));
    vfx::blendVertexTail(o, viewPos);
    vertex::setFade(o, FadeFloored.fade(v.texcoord17()));

    G.vertex(v, o);
    return o;
}
