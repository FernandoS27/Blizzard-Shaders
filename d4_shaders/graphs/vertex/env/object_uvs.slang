// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The props' vertex halves beyond the scene's routings (graphs/vertex/env/scene_uvs.slang).

#include "prelude.slangh"

/// The standard prop that dissolves (`prop_def_gbuff_basic_dissolve`,
/// `prop_def_gbuff_blenddir_dissolve`): the object-space position and the
/// appearance's box in world space for the dissolve's noise, then the blenddir
/// routing with a fifth map on uv0.
public struct PropDissolveUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float3x4 world = draw::world();
        o.setTexcoord7(v.position());
        o.setTexcoord8(vertex::boxInWorld(world[0], world[1], world[2]));
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord9(vertex::uvPair(0, uv0, 1, uv1));
        o.setTexcoord10(vertex::uvPair(0, uv1, 2, uv0));
        o.setTexcoord11(vertex::uvPair(3, 4, uv0));
    }
};
