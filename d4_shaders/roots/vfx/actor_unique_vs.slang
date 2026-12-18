// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root `vfx_actor_blend` (vertex) for the model surfaces a vertex animation texture moves
// (V5 round 3, fork V2): the VAT root's pose and animation (roots/object/vat_vs.slang), its
// matrices and fade, without last frame's, then the forward interpolants of its world position
// (vfx::blendVertexTail).

#include "prelude.slangh"

/// `igc_blb_vfx_actor_unique_mephisto_bubble_vat3_sbd*`: P's pose moved by A.
[shader("vertex")]
public Interpolants actor_blend_vat_vs_main<G : vertex::IGraph, P : vat::IPose, A : vat::IAnim>(VertexIn v)
{
    float3 p, n, t;
    P.pose(v, p, n, t);
    A.displace(v, p, n, t);
    float4 viewPos = vertex::applyRows(draw::worldView(), p);

    Interpolants o;
    o.setPosition(mul(scene::projection(), viewPos));
    o.setTexcoord0(float4(viewPos.xyz, 0.0));
    float3x3 normalMatrix = draw::normalMatrix();
    o.setTexcoord1(float4(normalize(mul(normalMatrix, n)), 0.0));
    // As the VAT root's: the tangent's w is the bitangent's sign alone.
    o.setTexcoord2(vertex::tangentOut(mul(normalMatrix, t), 1.0));
    vfx::blendVertexTail(o, viewPos);
    vertex::setFade(o, draw::fade());

    G.vertex(v, o);
    return o;
}
