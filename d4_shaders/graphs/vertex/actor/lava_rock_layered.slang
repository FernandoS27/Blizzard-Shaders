// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `procgen_lava_monster_opaque_pbr_rock_layeredDissolve`'s vertex half (layer 22), on the
// object root: the actor's raw sets and normal, the dissolve's map (transform 0) on uv1
// first, transforms 1..4 on uv0, transform 0 on uv0 again, and the raw vertex colour.

#include "prelude.slangh"

public struct LavaRockLayeredUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float4 color = v.color0();
        o.setColor0(float4(gammaDecode(color.xyz), color.w));
        vertex::actorRaw(v, o);
        o.setTexcoord11(float4(v.normal().xyz, 0.0));
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord12(vertex::uvPair(0, uv1, 1, uv0));
        o.setTexcoord13(vertex::uvPair(2, 3, uv0));
        o.setTexcoord14(vertex::uvPair(4, 0, uv0));
        o.setTexcoord15(color);
    }
};
