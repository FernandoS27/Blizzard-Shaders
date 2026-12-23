// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// What the world-space decals' box hands its pixels besides its frame (V7, root
// roots/vfx/decal_vs.slang): the box's place and turn in the world, as the world-space trails'
// vertex graph does (graphs/vertex/vfx/trail_world.slang).

#include "prelude.slangh"

/// In interpolant 2, and again in interpolant 3 where kCount is 2, the box's world x and y (xy)
/// and its x axis's x and y (zw).
public struct VfxDecalFrameTurned<let kCount : int> : IVfxDecalFrame
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float4 turn = float4(v.texcoord5().w, v.texcoord6().w, v.texcoord5().x, v.texcoord6().x);
        o.setTexcoord(2, turn);
        if (kCount == 2)
            o.setTexcoord(3, turn);
    }
};
