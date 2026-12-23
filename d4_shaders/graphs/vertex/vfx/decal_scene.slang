// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The environment's laid mesh (V7, roots/environment/instanced_vs.slang), `scene_def_gdeca_basic`:
// the linear vertex colour, whose alpha is the decal's, and its maps' sets.

#include "prelude.slangh"
__include "graphs/vertex/vfx/uvs";

/// The metal's, albedo's, normal's, dye mask's and roughness's transforms, all on the first set
/// (graphs/vfx/decal_surface.slang's VfxDecalSceneLayout).
public struct VfxDecalSceneUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float2 uv = v.texcoord0().xy;
        vfxSetColor(v, o);
        o.setTexcoord7(vertex::uvPair(0, uv, 1, uv));
        o.setTexcoord8(vertex::uvPair(2, uv, 3, uv));
        o.setTexcoord9(float4(uvTransform(4, uv), 0.0, 0.0));
    }
};
