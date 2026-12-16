// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The object vertex root: props and actors, one draw each, skinned through the
// segment's bone palette (a rigid one binds one bone at full weight). The
// object's matrices come from CBCommon, last frame's pose from CBTemporalBones.
// A graph that animates its vertices moves the skinned position, for this
// frame's pose and for last frame's.

implementing d4_shaders;
using namespace diablo4;

namespace diablo4::vertex
{
[ForceInline]
Interpolants objectVs<G : IGraph, A : IAnim>(VertexIn v)
{
    float4 pos = v.position();
    uint4 index = v.blendIndices();
    float4 weight = v.blendWeight();
    float3x4 skin = blendBones(gBones, index, weight);
    float3 p = mul(skin, pos);
    float3 n = mul((float3x3)skin, v.normal().xyz);
    A.displace(v, false, p, n);
    float4x4 worldView = draw::worldView();
    float4 viewPos = float4(applyRow(worldView[0], p), applyRow(worldView[1], p), applyRow(worldView[2], p),
                            applyRow(worldView[3], p));

    Interpolants o;
    o.setPosition(mul(scene::projection(), viewPos));
    o.setTexcoord0(float4(viewPos.xyz, 0.0));
    float3x3 normalMatrix = draw::normalMatrix();
    o.setTexcoord1(float4(normalize(mul(normalMatrix, n)), 0.0));
    o.setTexcoord2(tangentOut(mul(normalMatrix, mul((float3x3)skin, v.tangent().xyz)), v.tangent().w));

    float3 prevP = p;
    if (A.lastPose())
    {
        float3x4 prevSkin = blendBones(gTemporalBones, index, weight);
        float3 prevN = mul((float3x3)prevSkin, v.normal().xyz);
        prevP = mul(prevSkin, pos);
        A.displace(v, true, prevP, prevN);
    }
    float4x4 prevWorldView = draw::prevWorldView();
    o.setTexcoord4(prevClip(float3(applyRow(prevWorldView[0], prevP), applyRow(prevWorldView[1], prevP),
                                     applyRow(prevWorldView[2], prevP))));
    setFade(o, draw::fade());

    G.vertex(v, o);
    return o;
}
} // namespace diablo4::vertex

[shader("vertex")]
public Interpolants object_vs_main<G : vertex::IGraph>(VertexIn v)
{
    return vertex::objectVs<G, NoVertexAnim>(v);
}

[shader("vertex")]
public Interpolants object_anim_vs_main<G : vertex::IGraph, A : vertex::IAnim>(VertexIn v)
{
    return vertex::objectVs<G, A>(v);
}
