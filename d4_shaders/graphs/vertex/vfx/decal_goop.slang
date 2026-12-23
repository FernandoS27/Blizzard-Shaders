// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// What the goop decal's box hands its pixels besides its frame (V7, root
// roots/vfx/decal_vs.slang), as the goop particles' vertex graph does
// (graphs/vertex/vfx/particle_gbuffer.slang).

#include "prelude.slangh"

/// In interpolant 2 the deform's offset by where the box stands: its distance from the world's
/// origin by Shape Deform World Speed.
public struct VfxDecalFramePhased : IVfxDecalFrame
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float3 place = float3(v.texcoord5().w, v.texcoord6().w, v.texcoord7().w);
        o.setTexcoord2(float4(length(place) * mat(ShapeDeformWorldSpeed), 0.0, 0.0, 0.0));
    }
};
