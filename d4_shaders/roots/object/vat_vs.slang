// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The VAT root (P25): the object root for props a vertex animation texture
// moves (graphs/vertex/vat.slang). The animation turns the tangent as well as
// the normal, gives last frame's position itself, and the pose comes through
// the segment's palette or, for pieces without bones, as the mesh has it.

implementing d4_shaders;

/// Where a VAT draw's pose comes from.
public interface ID4VatPose
{
    /// This frame's object-space position, normal and tangent.
    static void pose(D4VertexIn v, out float3 position, out float3 normal, out float3 t);
    /// Last frame's object-space position, before the animation.
    static float3 lastPose(D4VertexIn v);
}

/// Through the palette (CBBones; last frame's CBTemporalBones).
public struct VatSkinned : ID4VatPose
{
    public static void pose(D4VertexIn v, out float3 position, out float3 normal, out float3 t)
    {
        float3x4 skin = d4BlendBones(gBones, v.blendIndices(), v.blendWeight());
        position = mul(skin, v.position());
        normal = mul((float3x3)skin, v.normal().xyz);
        t = mul((float3x3)skin, v.tangent().xyz);
    }

    public static float3 lastPose(D4VertexIn v)
    {
        return mul(d4BlendBones(gTemporalBones, v.blendIndices(), v.blendWeight()), v.position());
    }
};

/// The mesh as it is: pieces without bones, which only the animation moves.
public struct VatUnskinned : ID4VatPose
{
    public static void pose(D4VertexIn v, out float3 position, out float3 normal, out float3 t)
    {
        position = v.position().xyz;
        normal = v.normal().xyz;
        t = v.tangent().xyz;
    }

    public static float3 lastPose(D4VertexIn v) { return v.position().xyz; }
};

/// A VAT's animation of the pose.
public interface ID4VatAnim
{
    /// Whether last frame's position starts from last frame's pose.
    static bool readsLastPose();
    /// This frame's position moved, its normal and tangent turned (or replaced).
    static void displace(D4VertexIn v, inout float3 position, inout float3 normal, inout float3 tangent);
    /// Last frame's position, from @p lastPose (last frame's pose where
    /// readsLastPose, else this frame's) and this frame's moved @p position.
    static float3 last(D4VertexIn v, float3 position, float3 lastPose);
}

[shader("vertex")]
public D4Interpolants vat_vs_main<G : ID4VertexGraph, P : ID4VatPose, A : ID4VatAnim>(D4VertexIn v)
{
    float3 p, n, t;
    P.pose(v, p, n, t);
    A.displace(v, p, n, t);
    float4x4 worldView = d4WorldView();
    float4 viewPos = float4(d4ApplyRow(worldView[0], p), d4ApplyRow(worldView[1], p), d4ApplyRow(worldView[2], p),
                            d4ApplyRow(worldView[3], p));

    D4Interpolants o;
    o.setPosition(mul(d4Projection(), viewPos));
    o.setTexcoord0(float4(viewPos.xyz, 0.0));
    float3x3 normalMatrix = d4NormalMatrix();
    o.setTexcoord1(float4(normalize(mul(normalMatrix, n)), 0.0));
    // The VAT shaders leave the tangent's w unread: the bitangent's sign alone.
    o.setTexcoord2(d4TangentOut(mul(normalMatrix, t), 1.0));

    float3 lastPose = p;
    if (A.readsLastPose())
        lastPose = P.lastPose(v);
    float3 prevP = A.last(v, p, lastPose);
    float4x4 prevWorldView = d4PrevWorldView();
    o.setTexcoord4(d4PrevClip(float3(d4ApplyRow(prevWorldView[0], prevP), d4ApplyRow(prevWorldView[1], prevP),
                                     d4ApplyRow(prevWorldView[2], prevP))));
    d4SetFade(o, d4DrawFade());

    G.vertex(v, o);
    return o;
}
