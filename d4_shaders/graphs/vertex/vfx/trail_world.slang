// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The world-space trails' vertex graph (V5 round 2, fork T, roots/vfx/trail_vs.slang),
// `vfx_ropeOrTrail_uber_worldSpace_lit_pbr_pbrTex`: the lit trail's pairs, then the object's
// place and turn in the world for the pixel's world-space UVs.

#include "prelude.slangh"
__include "graphs/vertex/vfx/uvs";

/// G's interpolants, then in interpolant kAt the world's x and y translation (xy) and its x
/// axis's x and y (zw) [inferred: the pixel turns its world UVs by that axis's angle].
public struct VfxRopeWorldUvs<G : vertex::IGraph, let kAt : int> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        G.vertex(v, o);
        float3x4 world = draw::world();
        o.setTexcoord(kAt, float4(world[0].w, world[1].w, world[0].x, world[1].x));
    }
};
