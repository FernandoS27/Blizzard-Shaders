// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root of the sky's vertex programs (V5 round 4, fork K): the dome and the cloud and moon
// cards, one draw each, put a hair in front of the far plane. A slot keeps the interpolants
// it declares of the view position, normal, tangent, last frame's clip, and the forward
// effects' fog; the graph adds its UVs.

#include "prelude.slangh"

/// Where a sky draw's vertex sits in object space.
public interface ISkyPlace
{
    static float3 position(VertexIn v);
}

/// The vertex where the mesh holds it.
public struct SkyPlaceRaw : ISkyPlace
{
    public static float3 position(VertexIn v) { return v.position().xyz; }
};

/// The dome scaled by the material's `scale` (`sky_bg`).
public struct SkyPlaceScaled : ISkyPlace
{
    public static float3 position(VertexIn v) { return mat(Scale) * v.position().xyz; }
};

/// The card raised by the material's `offset` (`cloud_2d_dynamic_horizon`).
public struct SkyPlaceRaised : ISkyPlace
{
    public static float3 position(VertexIn v)
    {
        float3 p = v.position().xyz;
        return float3(p.xy, mat(Offset) + p.z);
    }
};

/// What clip z sits short of clip w: the sky draws at the far plane, a hair in front of it.
static const float kSkyDepthBias = -1.0e-5;

[shader("vertex")]
public Interpolants sky_vs_main<P : ISkyPlace, G : vertex::IGraph>(VertexIn v)
{
    float3 p = P.position(v);
    float4 viewPos = vertex::applyRows(draw::worldView(), p);
    float4 clip = mul(scene::projection(), viewPos);

    Interpolants o;
    o.setPosition(float4(clip.xy, clip.w + kSkyDepthBias, clip.w));
    o.setTexcoord0(float4(viewPos.xyz, 0.0));
    float3x3 normalMatrix = draw::normalMatrix();
    o.setTexcoord1(float4(normalize(mul(normalMatrix, v.normal().xyz)), 0.0));
    o.setTexcoord2(vertex::tangentOut(mul(normalMatrix, v.tangent().xyz), v.tangent().w));
    float4x4 prevWorldView = draw::prevWorldView();
    o.setTexcoord4(vertex::prevClip(float3(vertex::applyRow(prevWorldView[0], p), vertex::applyRow(prevWorldView[1], p),
                                           vertex::applyRow(prevWorldView[2], p))));
    vfx::blendVertexTail(o, viewPos);

    G.vertex(v, o);
    return o;
}
