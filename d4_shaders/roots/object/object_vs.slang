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

[ForceInline]
D4Interpolants d4ObjectVs<G : ID4VertexGraph, A : ID4VertexAnim>(D4VertexIn v)
{
    float4 pos = v.position();
    uint4 index = v.blendIndices();
    float4 weight = v.blendWeight();
    float3x4 skin = d4BlendBones(gBones, index, weight);
    float3 p = mul(skin, pos);
    float3 n = mul((float3x3)skin, v.normal().xyz);
    A.displace(v, false, p, n);
    float4x4 worldView = d4WorldView();
    float4 viewPos = float4(d4ApplyRow(worldView[0], p), d4ApplyRow(worldView[1], p), d4ApplyRow(worldView[2], p),
                            d4ApplyRow(worldView[3], p));

    D4Interpolants o;
    o.setPosition(mul(d4Projection(), viewPos));
    o.setTexcoord0(float4(viewPos.xyz, 0.0));
    float3x3 normalMatrix = d4NormalMatrix();
    o.setTexcoord1(float4(normalize(mul(normalMatrix, n)), 0.0));
    o.setTexcoord2(d4TangentOut(mul(normalMatrix, mul((float3x3)skin, v.tangent().xyz)), v.tangent().w));

    float3 prevP = p;
    if (A.lastPose())
    {
        float3x4 prevSkin = d4BlendBones(gTemporalBones, index, weight);
        float3 prevN = mul((float3x3)prevSkin, v.normal().xyz);
        prevP = mul(prevSkin, pos);
        A.displace(v, true, prevP, prevN);
    }
    float4x4 prevWorldView = d4PrevWorldView();
    o.setTexcoord4(d4PrevClip(float3(d4ApplyRow(prevWorldView[0], prevP), d4ApplyRow(prevWorldView[1], prevP),
                                     d4ApplyRow(prevWorldView[2], prevP))));
    d4SetFade(o, d4DrawFade());

    G.vertex(v, o);
    return o;
}

[shader("vertex")]
public D4Interpolants object_vs_main<G : ID4VertexGraph>(D4VertexIn v)
{
    return d4ObjectVs<G, NoVertexAnim>(v);
}

[shader("vertex")]
public D4Interpolants object_anim_vs_main<G : ID4VertexGraph, A : ID4VertexAnim>(D4VertexIn v)
{
    return d4ObjectVs<G, A>(v);
}
