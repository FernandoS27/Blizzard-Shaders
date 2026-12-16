// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The unskinned object root (P25): an object whose vertices take no bones, one
// draw each, posed by a policy (its rest pose moved by a vertex animation, or a
// pose read from textures). Its matrices come from CBCommon as the object
// root's do.

implementing d4_shaders;

/// Where an unskinned vertex sits.
public interface ID4ObjectPose
{
    /// This frame's object-space position and (unnormalised) normal.
    static void pose(D4VertexIn v, out float3 position, out float3 normal);
    /// The tangent the pixel half reads (TEXCOORD2), through @p normalMatrix.
    static float4 tangent(D4VertexIn v, float3x3 normalMatrix);
    /// Last frame's object-space position, this frame's being @p position.
    static float3 lastPosition(D4VertexIn v, float3 position) { return position; }
}

/// The vertex as it comes, moved by A; last frame's is the same rest pose,
/// moved by A as last frame's where A.lastPose() holds.
public struct ObjectRestPose<A : ID4VertexAnim> : ID4ObjectPose
{
    public static void pose(D4VertexIn v, out float3 position, out float3 normal)
    {
        position = v.position().xyz;
        normal = v.normal().xyz;
        A.displace(v, false, position, normal);
    }

    public static float4 tangent(D4VertexIn v, float3x3 normalMatrix)
    {
        return d4TangentOut(mul(normalMatrix, v.tangent().xyz), v.tangent().w);
    }

    public override static float3 lastPosition(D4VertexIn v, float3 position)
    {
        if (!A.lastPose())
            return position;
        float3 q = v.position().xyz;
        float3 m = v.normal().xyz;
        A.displace(v, true, q, m);
        return q;
    }
};

[shader("vertex")]
public D4Interpolants object_pose_vs_main<G : ID4VertexGraph, P : ID4ObjectPose>(D4VertexIn v)
{
    float3 p, n;
    P.pose(v, p, n);
    float4x4 worldView = d4WorldView();
    float4 viewPos = float4(d4ApplyRow(worldView[0], p), d4ApplyRow(worldView[1], p), d4ApplyRow(worldView[2], p),
                            d4ApplyRow(worldView[3], p));

    D4Interpolants o;
    o.setPosition(mul(d4Projection(), viewPos));
    o.setTexcoord0(float4(viewPos.xyz, 0.0));
    float3x3 normalMatrix = d4NormalMatrix();
    o.setTexcoord1(float4(normalize(mul(normalMatrix, n)), 0.0));
    o.setTexcoord2(P.tangent(v, normalMatrix));

    float3 prevP = P.lastPosition(v, p);
    float4x4 prevWorldView = d4PrevWorldView();
    o.setTexcoord4(d4PrevClip(float3(d4ApplyRow(prevWorldView[0], prevP), d4ApplyRow(prevWorldView[1], prevP),
                                     d4ApplyRow(prevWorldView[2], prevP))));
    d4SetFade(o, d4DrawFade());

    G.vertex(v, o);
    return o;
}
