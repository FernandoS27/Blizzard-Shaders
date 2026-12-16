// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The unskinned object root (P25): an object whose vertices take no bones, one
// draw each, posed by a policy (its rest pose moved by a vertex animation, or a
// pose read from textures). Its matrices come from CBCommon as the object
// root's do.

implementing d4_shaders;
using namespace diablo4;

namespace diablo4::vertex
{
/// Where an unskinned vertex sits.
public interface IObjectPose
{
    /// This frame's object-space position and (unnormalised) normal.
    static void pose(VertexIn v, out float3 position, out float3 normal);
    /// The tangent the pixel half reads (TEXCOORD2), through @p normalMatrix.
    static float4 tangent(VertexIn v, float3x3 normalMatrix);
    /// Last frame's object-space position, this frame's being @p position.
    static float3 lastPosition(VertexIn v, float3 position) { return position; }
}
} // namespace diablo4::vertex

/// The vertex as it comes, moved by A; last frame's is the same rest pose,
/// moved by A as last frame's where A.lastPose() holds.
public struct ObjectRestPose<A : vertex::IAnim> : vertex::IObjectPose
{
    public static void pose(VertexIn v, out float3 position, out float3 normal)
    {
        position = v.position().xyz;
        normal = v.normal().xyz;
        A.displace(v, false, position, normal);
    }

    public static float4 tangent(VertexIn v, float3x3 normalMatrix)
    {
        return vertex::tangentOut(mul(normalMatrix, v.tangent().xyz), v.tangent().w);
    }

    public override static float3 lastPosition(VertexIn v, float3 position)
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
public Interpolants object_pose_vs_main<G : vertex::IGraph, P : vertex::IObjectPose>(VertexIn v)
{
    float3 p, n;
    P.pose(v, p, n);
    float4x4 worldView = draw::worldView();
    float4 viewPos = float4(vertex::applyRow(worldView[0], p), vertex::applyRow(worldView[1], p), vertex::applyRow(worldView[2], p),
                            vertex::applyRow(worldView[3], p));

    Interpolants o;
    o.setPosition(mul(scene::projection(), viewPos));
    o.setTexcoord0(float4(viewPos.xyz, 0.0));
    float3x3 normalMatrix = draw::normalMatrix();
    o.setTexcoord1(float4(normalize(mul(normalMatrix, n)), 0.0));
    o.setTexcoord2(P.tangent(v, normalMatrix));

    float3 prevP = P.lastPosition(v, p);
    float4x4 prevWorldView = draw::prevWorldView();
    o.setTexcoord4(vertex::prevClip(float3(vertex::applyRow(prevWorldView[0], prevP), vertex::applyRow(prevWorldView[1], prevP),
                                     vertex::applyRow(prevWorldView[2], prevP))));
    vertex::setFade(o, draw::fade());

    G.vertex(v, o);
    return o;
}
