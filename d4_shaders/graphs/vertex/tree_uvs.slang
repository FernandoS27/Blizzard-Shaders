// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// SpeedTree's vertex halves. The UV, packed in POSITION.w and TEXCOORD0.w, goes
// through the material's first k transforms, two to an interpolant from
// TEXCOORD8; the pigment projection, the fade and the raw UV follow.

implementing d4_shaders;
using namespace diablo4;

namespace diablo4::speedtree
{
/// What a tree's graph writes from TEXCOORD8 on, given the root's pigment
/// projection and fade.
public interface IUvs
{
    static void vertex(VertexIn v, float3 pigment, float fade, inout Interpolants o);
}

/// The interpolants by index for the loops below. The case list (and its default) is
/// these programs' own: where dxc keeps a loop rolled, the switch stays in the program.
[ForceInline]
void setTreeTexcoord(inout Interpolants o, int index, float4 value)
{
    switch (index)
    {
    case 8: o.setTexcoord8(value); break;
    case 9: o.setTexcoord9(value); break;
    case 10: o.setTexcoord10(value); break;
    case 11: o.setTexcoord11(value); break;
    case 12: o.setTexcoord12(value); break;
    default: o.setTexcoord13(value); break;
    }
}

[ForceInline]
void uvs<let kTransforms : int>(VertexIn v, float3 pigment, float fade, inout Interpolants o)
{
    float2 uv = float2(v.position().w, v.texcoord0().w);
    int at = 8;
    for (int k = 0; k < kTransforms; k += 2)
    {
        float2 second = k + 1 < kTransforms ? uvTransform(k + 1, uv) : float2(0.0, 0.0);
        setTreeTexcoord(o, at++, float4(uvTransform(k, uv), second));
    }
    setTreeTexcoord(o, at, float4(pigment, 0.0));
    setTreeTexcoord(o, at + 1, float4(fade, 0.0, 0.0, 0.0));
    setTreeTexcoord(o, at + 2, float4(uv, 0.0, 0.0));
}
} // namespace diablo4::speedtree

/// SpeedTree 8's depth pre-pass (`speed_tree_8_alpha_pbr`'s pass 1).
public struct TreeUvs0 : speedtree::IUvs
{
    public static void vertex(VertexIn v, float3 pigment, float fade, inout Interpolants o)
    {
        speedtree::uvs<0>(v, pigment, fade, o);
    }
};

/// `speed_tree_8_alpha_pbr`, `speed_tree_8_opaque_pbr` without its detail.
public struct TreeUvs1 : speedtree::IUvs
{
    public static void vertex(VertexIn v, float3 pigment, float fade, inout Interpolants o)
    {
        speedtree::uvs<1>(v, pigment, fade, o);
    }
};

/// `speed_tree_8_opaque_pbr`, `speed_tree_9_opaque_pbr`.
public struct TreeUvs2 : speedtree::IUvs
{
    public static void vertex(VertexIn v, float3 pigment, float fade, inout Interpolants o)
    {
        speedtree::uvs<2>(v, pigment, fade, o);
    }
};

/// The emissive trees.
public struct TreeUvs3 : speedtree::IUvs
{
    public static void vertex(VertexIn v, float3 pigment, float fade, inout Interpolants o)
    {
        speedtree::uvs<3>(v, pigment, fade, o);
    }
};

/// `speed_tree_8_opaque_pbr` permutations 4 and 6, `speed_tree_8_opaque_pbr_layered`.
public struct TreeUvs5 : speedtree::IUvs
{
    public static void vertex(VertexIn v, float3 pigment, float fade, inout Interpolants o)
    {
        speedtree::uvs<5>(v, pigment, fade, o);
    }
};
