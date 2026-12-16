// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex halves of P32's layered blends (fork B) that the UV list
// (env_basic_extra_uvs.slang) cannot route: the props' world-Z gradient and
// the shadow's reveal start.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// `prop_def_gsoft_layered_2_WorldZGradient`: Layered2WorldZGradientUvs on a
/// prop: the position, uv0 raw, the two layers' maps on both sets, then the
/// box edge and the position turned by the object's world rows, the side
/// picked by the world's up in object space (CBCommon 52..54's z).
public struct Layered2PropWorldZGradientUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float4 p = v.position();
        o.setTexcoord7(p);
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord8(float4(uv0, 0.0, 0.0));
        o.setTexcoord9(float4(uvTransform(0, uv0), uvTransform(0, uv1)));
        o.setTexcoord10(float4(uvTransform(1, uv0), uvTransform(1, uv1)));

        float3 up = mad(float3(gCommon[52].z, gCommon[53].z, gCommon[54].z), mat(SecondLayerFlip) * 2.0 + -1.0, 0.0);
        float3 side = clamp(float3(sign(up)), 0.0, 1.0);
        bool custom = mat(UseCustomBBox) > 0.5;
        float3 high = custom ? float3(mat(CustomBBoxXMax), mat(CustomBBoxYMax), mat(CustomBBoxZMax)) : actor::boundsMax().xyz;
        float3 low = custom ? float3(mat(CustomBBoxXMin), mat(CustomBBoxYMin), mat(CustomBBoxZMin)) : actor::boundsMin().xyz;
        float3x4 world = draw::world();
        float3 edge = vertex::worldTurn(world[0], world[1], world[2], lerp(low, high, side));
        float3 at = vertex::worldTurn(world[0], world[1], world[2], p.xyz);
        o.setTexcoord11(float4(edge, at.x));
        o.setTexcoord12(float4(at.yz, 0.0, 0.0));
    }
};

/// `prop_def_gbuff_layered_2_directional_blend_shadow`: L's sets, then the
/// reveal's start (EnvStartPosition) through the object's world rows.
public struct PropShadowStartUvs<L : vertex::IGraph> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        L.vertex(v, o);
        float3x4 world = draw::world();
        float3 start = float3(mat(EnvStartPositionX), mat(EnvStartPositionY), mat(EnvStartPositionZ));
        o.setTexcoord12(float4(vertex::applyRow(world[0], start), vertex::applyRow(world[1], start), vertex::applyRow(world[2], start), 0.0));
    }
};
