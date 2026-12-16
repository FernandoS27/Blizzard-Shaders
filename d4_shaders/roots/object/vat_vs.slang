// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The VAT root (P25): the object root for props a vertex animation texture
// moves (graphs/vertex/vat.slang). The animation turns the tangent as well as
// the normal, gives last frame's position itself, and the pose comes through
// the segment's palette or, for pieces without bones, as the mesh has it.

implementing d4_shaders;
using namespace diablo4;

namespace diablo4::vat
{
/// Where a VAT draw's pose comes from.
public interface IPose
{
    /// This frame's object-space position, normal and tangent.
    static void pose(VertexIn v, out float3 position, out float3 normal, out float3 t);
    /// Last frame's object-space position, before the animation.
    static float3 lastPose(VertexIn v);
}

/// A VAT's animation of the pose.
public interface IAnim
{
    /// Whether last frame's position starts from last frame's pose.
    static bool readsLastPose();
    /// This frame's position moved, its normal and tangent turned (or replaced).
    static void displace(VertexIn v, inout float3 position, inout float3 normal, inout float3 tangent);
    /// Last frame's position, from @p lastPose (last frame's pose where
    /// readsLastPose, else this frame's) and this frame's moved @p position.
    static float3 last(VertexIn v, float3 position, float3 lastPose);
}
} // namespace diablo4::vat

/// Through the palette (CBBones; last frame's CBTemporalBones).
public struct VatSkinned : vat::IPose
{
    public static void pose(VertexIn v, out float3 position, out float3 normal, out float3 t)
    {
        float3x4 skin = vertex::blendBones(gBones, v.blendIndices(), v.blendWeight());
        position = mul(skin, v.position());
        normal = mul((float3x3)skin, v.normal().xyz);
        t = mul((float3x3)skin, v.tangent().xyz);
    }

    public static float3 lastPose(VertexIn v)
    {
        return mul(vertex::blendBones(gTemporalBones, v.blendIndices(), v.blendWeight()), v.position());
    }
};

/// The mesh as it is: pieces without bones, which only the animation moves.
public struct VatUnskinned : vat::IPose
{
    public static void pose(VertexIn v, out float3 position, out float3 normal, out float3 t)
    {
        position = v.position().xyz;
        normal = v.normal().xyz;
        t = v.tangent().xyz;
    }

    public static float3 lastPose(VertexIn v) { return v.position().xyz; }
};

[shader("vertex")]
public Interpolants vat_vs_main<G : vertex::IGraph, P : vat::IPose, A : vat::IAnim>(VertexIn v)
{
    float3 p, n, t;
    P.pose(v, p, n, t);
    A.displace(v, p, n, t);
    float4x4 worldView = draw::worldView();
    float4 viewPos = float4(vertex::applyRow(worldView[0], p), vertex::applyRow(worldView[1], p), vertex::applyRow(worldView[2], p),
                            vertex::applyRow(worldView[3], p));

    Interpolants o;
    o.setPosition(mul(scene::projection(), viewPos));
    o.setTexcoord0(float4(viewPos.xyz, 0.0));
    float3x3 normalMatrix = draw::normalMatrix();
    o.setTexcoord1(float4(normalize(mul(normalMatrix, n)), 0.0));
    // The VAT shaders leave the tangent's w unread: the bitangent's sign alone.
    o.setTexcoord2(vertex::tangentOut(mul(normalMatrix, t), 1.0));

    float3 lastPose = p;
    if (A.readsLastPose())
        lastPose = P.lastPose(v);
    float3 prevP = A.last(v, p, lastPose);
    float4x4 prevWorldView = draw::prevWorldView();
    o.setTexcoord4(vertex::prevClip(float3(vertex::applyRow(prevWorldView[0], prevP), vertex::applyRow(prevWorldView[1], prevP),
                                     vertex::applyRow(prevWorldView[2], prevP))));
    vertex::setFade(o, draw::fade());

    G.vertex(v, o);
    return o;
}
