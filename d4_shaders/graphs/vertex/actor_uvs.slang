// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The actors' vertex halves, on the object root: the object-space position,
// both raw UV sets and, where the pixel graph reads it, the object-space
// normal; then the material's UV transforms, two to an interpolant.

implementing d4_shaders;
using namespace diablo4;

namespace diablo4::vertex
{
/// The interpolants by index for the loops below. The case list (and its default) is
/// these programs' own: where dxc keeps a loop rolled, the switch stays in the program.
[ForceInline]
void setActorTexcoord(inout Interpolants o, int index, float4 value)
{
    switch (index)
    {
    case 10: o.setTexcoord10(value); break;
    case 11: o.setTexcoord11(value); break;
    case 12: o.setTexcoord12(value); break;
    case 13: o.setTexcoord13(value); break;
    case 14: o.setTexcoord14(value); break;
    case 15: o.setTexcoord15(value); break;
    case 16: o.setTexcoord16(value); break;
    case 18: o.setTexcoord18(value); break;
    case 19: o.setTexcoord19(value); break;
    default: o.setTexcoord17(value); break;
    }
}

/// The raw halves every actor graph writes. A graph that takes the vertex
/// colour has it in linear on COLOR0, and the root's fade moves to COLOR1.
[ForceInline]
void actorRaw(VertexIn v, inout Interpolants o)
{
#ifdef D4_IO_AT_COLOR1
    float4 color = v.color0();
    o.setColor0(float4(gammaDecode(color.xyz), color.w));
#endif
    o.setTexcoord7(v.position());
    o.setTexcoord8(float4(v.texcoord0().xy, 0.0, 0.0));
    o.setTexcoord9(float4(v.texcoord1().xy, 0.0, 0.0));
}
} // namespace diablo4::vertex

/// Most actor shaders: the raw normal at TEXCOORD kNormal (none at 0), then
/// the first kCount transforms on uv0 from the next interpolant (TEXCOORD10
/// without a normal).
public struct ActorUvs<let kNormal : int, let kCount : int> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        vertex::actorRaw(v, o);
        if (kNormal != 0)
            o.setTexcoord(kNormal, float4(v.normal().xyz, 0.0));
        float2 uv0 = v.texcoord0().xy;
        int at = kNormal != 0 ? kNormal + 1 : 10;
        for (int k = 0; k < kCount; k += 2)
        {
            float2 second = k + 1 < kCount ? uvTransform(k + 1, uv0) : float2(0.0, 0.0);
            vertex::setActorTexcoord(o, at++, float4(uvTransform(k, uv0), second));
        }
    }
};

/// `monster_opaque_skin_layeredDissolve`: the dissolve's map (transform 0)
/// on uv1 first, transforms 1..9 on uv0, then transform 0 on uv0.
public struct ActorLayeredDissolveUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        vertex::actorRaw(v, o);
        o.setTexcoord11(float4(v.normal().xyz, 0.0));
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord12(float4(uvTransform(0, uv1), uvTransform(1, uv0)));
        o.setTexcoord13(float4(uvTransform(2, uv0), uvTransform(3, uv0)));
        o.setTexcoord14(float4(uvTransform(4, uv0), uvTransform(5, uv0)));
        o.setTexcoord15(float4(uvTransform(6, uv0), uvTransform(7, uv0)));
        o.setTexcoord16(float4(uvTransform(8, uv0), uvTransform(9, uv0)));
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
        o.setTexcoord12(float4(uvTransform(0, uv0), uvTransform(1, uv1)));
        o.setTexcoord13(float4(uvTransform(2, uv0), uvTransform(3, uv0)));
        o.setTexcoord14(float4(uvTransform(4, uv0), uvTransform(5, uv0)));
        o.setTexcoord15(float4(uvTransform(6, uv0), uvTransform(7, uv0)));
        o.setTexcoord16(float4(uvTransform(8, uv0), uvTransform(9, uv0)));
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
                vertex::setActorTexcoord(o, at++, float4(uvTransform(k, uv0), uvTransform(k, uv1)));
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
