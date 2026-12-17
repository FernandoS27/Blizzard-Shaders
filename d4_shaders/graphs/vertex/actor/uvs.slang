// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The actors' vertex halves, on the object root: the object-space position,
// both raw UV sets and, where the pixel graph reads it, the object-space
// normal; then the material's UV transforms, two to an interpolant.

#include "prelude.slangh"

namespace diablo4::vertex
{

} // namespace diablo4::vertex

/// `monster_opaque_skin_layeredDissolve`: the dissolve's map (transform 0)
/// on uv1 first, transforms 1..9 on uv0, then transform 0 on uv0.
public struct ActorLayeredDissolveUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        vertex::actorRaw(v, o);
        o.setTexcoord11(float4(v.normal().xyz, 0.0));
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord12(vertex::uvPair(0, uv1, 1, uv0));
        o.setTexcoord13(vertex::uvPair(2, 3, uv0));
        o.setTexcoord14(vertex::uvPair(4, 5, uv0));
        o.setTexcoord15(vertex::uvPair(6, 7, uv0));
        o.setTexcoord16(vertex::uvPair(8, 9, uv0));
        o.setTexcoord17(float4(uvTransform(0, uv0), 0.0, 0.0));
    }
};

/// `monster_opaque_skin_dissolve_UVSet1`: transform 1 on uv1.
public struct ActorDissolveUvSet1Uvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        vertex::actorRaw(v, o);
        o.setTexcoord11(float4(v.normal().xyz, 0.0));
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord12(vertex::uvPair(0, uv0, 1, uv1));
        o.setTexcoord13(vertex::uvPair(2, 3, uv0));
        o.setTexcoord14(vertex::uvPair(4, 5, uv0));
        o.setTexcoord15(vertex::uvPair(6, 7, uv0));
        o.setTexcoord16(vertex::uvPair(8, 9, uv0));
    }
};

/// `IGC_doublesided_pbr`: as ActorUvs, with the vertex colour (linear) on COLOR0 in
/// place of the fade, which it has no room for.
public struct ActorColorUvs<let kNormal : int, let kCount : int> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float4 color = v.color0();
        o.setColor0(float4(gammaDecode(color.xyz), color.w));
        ActorUvs<kNormal, kCount>.vertex(v, o);
    }
};

/// `monster_unique_warlock_summon`: the appearance's box in world space on TEXCOORD8,
/// so the raw UV sets move one interpolant on; the raw normal at 12, the transforms
/// from 13. The kDual from transform 8 go on both sets, an interpolant each.
public struct WarlockSummonUvs<let kCount : int, let kDual : int> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float3x4 w = draw::world();
        o.setTexcoord7(v.position());
        o.setTexcoord8(vertex::boxInWorld(w[0], w[1], w[2]));
        o.setTexcoord9(float4(v.texcoord0().xy, 0.0, 0.0));
        o.setTexcoord10(float4(v.texcoord1().xy, 0.0, 0.0));
        o.setTexcoord12(float4(v.normal().xyz, 0.0));
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        int at = 13;
        for (int k = 0; k < kCount;)
        {
            if (k >= 8 && k < 8 + kDual)
            {
                vertex::setActorTexcoord(o, at++, vertex::uvPair(k, uv0, k, uv1));
                k += 1;
            }
            else
            {
                float2 second = k + 1 < kCount ? uvTransform(k + 1, uv0) : float2(0.0, 0.0);
                vertex::setActorTexcoord(o, at++, float4(uvTransform(k, uv0), second));
                k += 2;
            }
        }
    }
};
