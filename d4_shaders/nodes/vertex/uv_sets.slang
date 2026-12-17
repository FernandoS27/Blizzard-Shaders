// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// What the vertex halves of several families share: the actors' raw halves and
// transforms, the env's raw sets and origins, and the codes of a packed UV list.

#include "prelude.slangh"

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

// EnvUvList's codes, as tools/d4_shaders_cfg.py writes them. A half: zeros, a raw UV set,
// or from kListTransform on, transform k on uv s as kListTransform + 2k + s. A whole
// interpolant, by its first half's code: the object-space position, the instance's
// TEXCOORD16, the raw normal, the appearance's box in world space from the instance's or
// the object's rows, the flicker seed from either's origin.
static const int kListZero = 0;

static const int kListUv0 = 1;

static const int kListUv1 = 2;

static const int kListAnimated = 3;

static const int kListObjectPosition = 4;

static const int kListInstanceTexcoord16 = 5;

static const int kListRawNormal = 6;

static const int kListInstanceBox = 7;

static const int kListObjectBox = 8;

static const int kListInstanceSeed = 9;

static const int kListObjectSeed = 10;

static const int kListUv2 = 11;

static const int kListUv3 = 12;

static const int kListTransform = 16;

/// Code @p at of a list packed six bits a code, five codes to an int.
[ForceInline]
int listCode(int codes[5], int at) { return (codes[at / 5] >> (6 * (at % 5))) & 63; }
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

/// What leads a program's transformed UVs.
public interface IEnvRawUvs
{
    static void raw(VertexIn v, inout Interpolants o);
}

/// Where the flickering emissives take their seed: the sum of the object's
/// world position.
public interface IEnvOrigin
{
    static float3 origin(VertexIn v);
}

public struct InstanceOrigin : IEnvOrigin
{
    public static float3 origin(VertexIn v) { return float3(v.texcoord5().w, v.texcoord6().w, v.texcoord7().w); }
}

public struct ObjectOrigin : IEnvOrigin
{
    public static float3 origin(VertexIn v)
    {
        float3x4 world = draw::world();
        return float3(world[0].w, world[1].w, world[2].w);
    }
};
