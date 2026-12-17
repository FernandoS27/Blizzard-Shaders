// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The forward trail and rope vertex root (V3, fork V), `vfx_ropeOrTrail_blend_uber_unlit`: the
// G-buffer rope's vertex (roots/vfx/vfx_rope_vs.slang), a strip built in object space with
// CBCommon's matrices, without last frame's clip and with the forward interpolants instead.

#include "prelude.slangh"

[shader("vertex")]
public Interpolants vfx_trail_vs_main<G : vertex::IGraph>(VertexIn v)
{
    float3 p = v.position().xyz;
    float4x4 worldView = draw::worldView();
    float4 viewPos = float4(vertex::applyRow(worldView[0], p), vertex::applyRow(worldView[1], p),
                            vertex::applyRow(worldView[2], p), vertex::applyRow(worldView[3], p));

    Interpolants o;
    o.setPosition(mul(scene::projection(), viewPos));
    o.setTexcoord0(float4(viewPos.xyz, 0.0));
    float3x3 normalMatrix = draw::normalMatrix();
    o.setTexcoord1(float4(normalize(mul(normalMatrix, v.normal().xyz)), 0.0));
    o.setTexcoord2(vertex::tangentOut(mul(normalMatrix, v.tangent().xyz), v.tangent().w));
    vfx::blendVertexTail(o, viewPos);

    G.vertex(v, o);
    return o;
}
