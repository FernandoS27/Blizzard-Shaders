// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The props' vertex halves beyond the scene's routings (scene_uvs.slang).

implementing d4_shaders;

/// The standard prop that dissolves (`prop_def_gbuff_basic_dissolve`,
/// `prop_def_gbuff_blenddir_dissolve`): the object-space position and the
/// appearance's box in world space for the dissolve's noise, then the blenddir
/// routing with a fifth map on uv0.
public struct PropDissolveUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float3x4 world = d4World();
        o.setTexcoord7(v.position());
        o.setTexcoord8(d4BoxInWorld(world[0], world[1], world[2]));
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord9(float4(d4UvTransform(0, uv0), d4UvTransform(1, uv1)));
        o.setTexcoord10(float4(d4UvTransform(0, uv1), d4UvTransform(2, uv0)));
        o.setTexcoord11(float4(d4UvTransform(3, uv0), d4UvTransform(4, uv0)));
    }
};
