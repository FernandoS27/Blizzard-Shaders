// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex halves of P32's layered blends (fork B) that the UV list
// (env_basic_extra_uvs.slang) cannot route: the props' world-Z gradient and
// the shadow's reveal start.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// `prop_def_gsoft_layered_2_WorldZGradient`: Layered2WorldZGradientUvs on a
/// prop: the position, uv0 raw, the two layers' maps on both sets, then the
/// box edge and the position turned by the object's world rows, the side
/// picked by the world's up in object space (CBCommon 52..54's z).
public struct Layered2PropWorldZGradientUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float4 p = v.position();
        o.setTexcoord7(p);
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord8(float4(uv0, 0.0, 0.0));
        o.setTexcoord9(float4(d4UvTransform(0, uv0), d4UvTransform(0, uv1)));
        o.setTexcoord10(float4(d4UvTransform(1, uv0), d4UvTransform(1, uv1)));

        float3 up = mad(float3(gCommon[52].z, gCommon[53].z, gCommon[54].z), mat(SecondLayerFlip) * 2.0 + -1.0, 0.0);
        float3 side = clamp(float3(sign(up)), 0.0, 1.0);
        bool custom = mat(UseCustomBBox) > 0.5;
        float3 high = custom ? float3(mat(CustomBBoxXMax), mat(CustomBBoxYMax), mat(CustomBBoxZMax)) : d4BoundsMax().xyz;
        float3 low = custom ? float3(mat(CustomBBoxXMin), mat(CustomBBoxYMin), mat(CustomBBoxZMin)) : d4BoundsMin().xyz;
        float3x4 world = d4World();
        float3 edge = d4WorldTurn(world[0], world[1], world[2], lerp(low, high, side));
        float3 at = d4WorldTurn(world[0], world[1], world[2], p.xyz);
        o.setTexcoord11(float4(edge, at.x));
        o.setTexcoord12(float4(at.yz, 0.0, 0.0));
    }
};

/// `prop_def_gbuff_layered_2_directional_blend_shadow`: L's sets, then the
/// reveal's start (EnvStartPosition) through the object's world rows.
public struct PropShadowStartUvs<L : ID4VertexGraph> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        L.vertex(v, o);
        float3x4 world = d4World();
        float3 start = float3(mat(EnvStartPositionX), mat(EnvStartPositionY), mat(EnvStartPositionZ));
        o.setTexcoord12(float4(d4ApplyRow(world[0], start), d4ApplyRow(world[1], start), d4ApplyRow(world[2], start), 0.0));
    }
};
