// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The actors' vertex halves, on the object root: the object-space position,
// both raw UV sets and, where the pixel graph reads it, the object-space
// normal; then the material's UV transforms, two to an interpolant.

implementing d4_shaders;

[ForceInline]
void d4SetActorTexcoord(inout D4Interpolants o, int index, float4 value)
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
void d4ActorRaw(D4VertexIn v, inout D4Interpolants o)
{
#ifdef D4_IO_AT_COLOR1
    float4 c = v.color0();
    o.setColor0(float4(d4GammaDecode(c.xyz), c.w));
#endif
    o.setTexcoord7(v.position());
    o.setTexcoord8(float4(v.texcoord0().xy, 0.0, 0.0));
    o.setTexcoord9(float4(v.texcoord1().xy, 0.0, 0.0));
}

/// Most actor shaders: the raw normal at TEXCOORD kNormal (none at 0), then
/// the first kCount transforms on uv0 from the next interpolant (TEXCOORD10
/// without a normal).
public struct ActorUvs<let kNormal : int, let kCount : int> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        d4ActorRaw(v, o);
        if (kNormal != 0)
            d4SetActorTexcoord(o, kNormal, float4(v.normal().xyz, 0.0));
        float2 uv0 = v.texcoord0().xy;
        int at = kNormal != 0 ? kNormal + 1 : 10;
        for (int k = 0; k < kCount; k += 2)
        {
            float2 second = k + 1 < kCount ? d4UvTransform(k + 1, uv0) : float2(0.0, 0.0);
            d4SetActorTexcoord(o, at++, float4(d4UvTransform(k, uv0), second));
        }
    }
};

/// `monster_opaque_skin_layeredDissolve`: the dissolve's map (transform 0)
/// on uv1 first, transforms 1..9 on uv0, then transform 0 on uv0.
public struct ActorLayeredDissolveUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        d4ActorRaw(v, o);
        o.setTexcoord11(float4(v.normal().xyz, 0.0));
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord12(float4(d4UvTransform(0, uv1), d4UvTransform(1, uv0)));
        o.setTexcoord13(float4(d4UvTransform(2, uv0), d4UvTransform(3, uv0)));
        o.setTexcoord14(float4(d4UvTransform(4, uv0), d4UvTransform(5, uv0)));
        o.setTexcoord15(float4(d4UvTransform(6, uv0), d4UvTransform(7, uv0)));
        o.setTexcoord16(float4(d4UvTransform(8, uv0), d4UvTransform(9, uv0)));
        o.setTexcoord17(float4(d4UvTransform(0, uv0), 0.0, 0.0));
    }
};

/// `monster_opaque_skin_dissolve_UVSet1`: transform 1 on uv1.
public struct ActorDissolveUvSet1Uvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        d4ActorRaw(v, o);
        o.setTexcoord11(float4(v.normal().xyz, 0.0));
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord12(float4(d4UvTransform(0, uv0), d4UvTransform(1, uv1)));
        o.setTexcoord13(float4(d4UvTransform(2, uv0), d4UvTransform(3, uv0)));
        o.setTexcoord14(float4(d4UvTransform(4, uv0), d4UvTransform(5, uv0)));
        o.setTexcoord15(float4(d4UvTransform(6, uv0), d4UvTransform(7, uv0)));
        o.setTexcoord16(float4(d4UvTransform(8, uv0), d4UvTransform(9, uv0)));
    }
};

/// `IGC_doublesided_pbr`: as ActorUvs, with the vertex colour (linear) on COLOR0 in
/// place of the fade, which it has no room for.
public struct ActorColorUvs<let kNormal : int, let kCount : int> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float4 c = v.color0();
        o.setColor0(float4(d4GammaDecode(c.xyz), c.w));
        ActorUvs<kNormal, kCount>.vertex(v, o);
    }
};

/// `monster_unique_warlock_summon`: the appearance's box in world space on TEXCOORD8,
/// so the raw UV sets move one interpolant on; the raw normal at 12, the transforms
/// from 13. The kDual from transform 8 go on both sets, an interpolant each.
public struct WarlockSummonUvs<let kCount : int, let kDual : int> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float3x4 w = d4World();
        o.setTexcoord7(v.position());
        o.setTexcoord8(d4BoxInWorld(w[0], w[1], w[2]));
        o.setTexcoord9(float4(v.texcoord0().xy, 0.0, 0.0));
        o.setTexcoord10(float4(v.texcoord1().xy, 0.0, 0.0));
        o.setTexcoord12(float4(v.normal().xyz, 0.0));
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        int at = 13;
        for (int k = 0; k < kCount;)
        {
            if (k >= 8 && k < 8 + kDual)
            {
                d4SetActorTexcoord(o, at++, float4(d4UvTransform(k, uv0), d4UvTransform(k, uv1)));
                k += 1;
            }
            else
            {
                float2 second = k + 1 < kCount ? d4UvTransform(k + 1, uv0) : float2(0.0, 0.0);
                d4SetActorTexcoord(o, at++, float4(d4UvTransform(k, uv0), second));
                k += 2;
            }
        }
    }
};
