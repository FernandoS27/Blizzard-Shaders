// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex-animation-texture props (P25), on the VAT root (roots/object/vat_vs.slang):
// Houdini's VAT exports, a frame a band of rows of textures 149 (position, and in w
// the rotation's dropped lane and the scale) and 150 (rotation), a piece or vertex a
// column, both read at uv1. The rigid bodies (`_vat_rigid_body_dynamic`,
// `IGC_opaque_pbr_rbd_vat`) turn each piece about its pivot and move it; the soft
// body (`_vat_soft_body_deformation`) moves each vertex and takes its normal and
// tangent from the rotation. The textures keep Houdini's axes [inferred]: x and y
// swapped, in centimetres. Where the permutation blends, it reads two frames.

#include "prelude.slangh"

namespace diablo4::vat
{
/// The soft body's step back to last frame: the speed over 200 [inferred: half a frame].
static const float kSoftStepBack = 0.005;

/// A soft body's vertex at @p position moved by @p at, its texel; at the origin
/// where its uv1.y reaches 0.9.
float3 softMove(VertexIn v, float3 at, float3 position)
{
    return v.texcoord1().y >= vat::kHiddenRow ? float3(0.0, 0.0, 0.0) : at.yxz * vat::kToMetres + position;
}
} // namespace diablo4::vat

public struct VatOneFrame : vat::IFrames
{
    public static bool blended() { return false; }
};

public struct VatTwoFrames : vat::IFrames
{
    public static bool blended() { return true; }
};

public struct VatNoSettle : vat::ISettle
{
    public static float3 settle(VertexIn v, float3 position) { return position; }
};

/// `IGC_opaque_pbr_rbd_vat`: the moved position drawn from the bind pose's by
/// how far it went: at half DistPrecision none of the way, from DistPrecision on
/// all of it [inferred: pieces near their rest settle on it].
public struct VatSettleNearBind : vat::ISettle
{
    public static float3 settle(VertexIn v, float3 position)
    {
        float3 bind = v.position().xyz;
        float3 toBind = bind - position;
        float weight = min((sqrt((toBind.x * toBind.x + toBind.y * toBind.y) + toBind.z * toBind.z) * 2.0) /
                           mat(VertAnimVATDistPrecision) - 1.0, 1.0);
        return (position - bind) * weight + bind;
    }
};

/// The rigid bodies: each piece turned about its pivot and moved; the normal
/// and tangent turned with it. Last frame's position is last frame's pose
/// moved by the pose of last frame's age.
public struct VatRigid<F : vat::IFrames, S : vat::ISettle> : vat::IAnim
{
    public static bool readsLastPose() { return true; }

    public static void displace(VertexIn v, inout float3 position, inout float3 normal, inout float3 tangent)
    {
        vat::Piece piece = vat::piece<F>(v, appearance::age());
        normal = normalize(vat::turn(piece.q, normal.yxz)).yxz;
        tangent = normalize(vat::turn(piece.q, tangent.yxz)).yxz;
        position = S.settle(v, vat::rigidMove<F>(v, piece, position));
    }

    public static float3 last(VertexIn v, float3 position, float3 lastPose)
    {
        return S.settle(v, vat::rigidMove<F>(v, vat::piece<F>(v, vat::lastAge()), lastPose));
    }
};

/// The soft body: each vertex moved by its texel's position (vat::softMove); its
/// tangent and normal the rotation's x and z axes. Last frame's position is this frame's stepped back along the
/// frames' difference, by the speed over 200 [inferred: half a frame's motion].
public struct VatSoftBody<F : vat::IFrames> : vat::IAnim
{
    public static bool readsLastPose() { return false; }

    public static void displace(VertexIn v, inout float3 position, inout float3 normal, inout float3 tangent)
    {
        vat::Frames frames = vat::frames(v, appearance::age());
        float3 halfXA = vat::halfAxisX(vat::rotationTexel(frames.uvA)), halfZA = vat::halfAxisZ(vat::rotationTexel(frames.uvA));
        float3 at = vat::position(frames.uvA).xyz;
        if (!F.blended())
        {
            tangent = float3(halfXA.x * 2.0 + 1.0, halfXA.y * 2.0, halfXA.z * 2.0);
            normal = float3(halfZA.x * 2.0, halfZA.y * 2.0, halfZA.z * 2.0 + 1.0);
        }
        else
        {
            // The axes blended as the game's compiler left them: where an axis
            // lane carries the 1, its whole value; elsewhere the halves, then doubled.
            float3 halfXB = vat::halfAxisX(vat::rotationTexel(frames.uvB)),
                   halfZB = vat::halfAxisZ(vat::rotationTexel(frames.uvB));
            float xA = halfXA.x * 2.0 + 1.0, xB = halfXB.x * 2.0 + 1.0;
            float zA = halfZA.z * 2.0 + 1.0, zB = halfZB.z * 2.0 + 1.0;
            tangent = float3((xB - xA) * frames.t + xA, ((halfXB.y - halfXA.y) * frames.t + halfXA.y) * 2.0,
                       ((halfXB.z - halfXA.z) * frames.t + halfXA.z) * 2.0);
            normal = float3(((halfZB.x - halfZA.x) * frames.t + halfZA.x) * 2.0, ((halfZB.y - halfZA.y) * frames.t + halfZA.y) * 2.0,
                       (zB - zA) * frames.t + zA);
            at = (vat::position(frames.uvB).xyz - at) * frames.t + at;
        }
        tangent = normalize(tangent).yxz;
        normal = normalize(normal).yxz;
        position = vat::softMove(v, at, position);
    }

    public static float3 last(VertexIn v, float3 position, float3 lastPose)
    {
        vat::Frames frames = vat::frames(v, appearance::age());
        float3 back = vat::position(frames.uvA).xyz - vat::position(frames.uvB).xyz;
        return (vat::speed() * vat::kSoftStepBack) * back.yxz + position;
    }
};

/// The soft body for a blur, which reads no normal: moved alone. Its rotation
/// map is left out because WGSL keeps a sample nothing reads.
public struct VatSoftBodyMoved : vat::IAnim
{
    public static bool readsLastPose() { return false; }

    public static void displace(VertexIn v, inout float3 position, inout float3 normal, inout float3 tangent)
    {
        position = vat::softMove(v, vat::position(vat::frames(v, appearance::age()).uvA).xyz, position);
    }

    public static float3 last(VertexIn v, float3 position, float3 lastPose) { return position; }
};

// ---- the routings: which UV set goes where -----------------------------------------

/// `prop_def_gbuff_basic_vertAnim_vat_rigid_body_dynamic`: uv1, uv2 and uv3 as
/// they are, then BlendDirUvs's maps from TEXCOORD10.
public struct VatBasicUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(float4(uv1, 0.0, 0.0));
        o.setTexcoord8(float4(v.texcoord2().xy, 0.0, 0.0));
        o.setTexcoord9(float4(v.texcoord3().xy, 0.0, 0.0));
        o.setTexcoord10(vertex::uvPair(0, uv0, 1, uv1));
        o.setTexcoord11(vertex::uvPair(0, uv1, 2, uv0));
        o.setTexcoord12(float4(uvTransform(3, uv0), 0.0, 0.0));
    }
};

/// The soft body: uv1 as it is, then BlendDirUvs's maps from TEXCOORD8.
public struct VatSoftUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(float4(uv1, 0.0, 0.0));
        o.setTexcoord8(vertex::uvPair(0, uv0, 1, uv1));
        o.setTexcoord9(vertex::uvPair(0, uv1, 2, uv0));
        o.setTexcoord10(float4(uvTransform(3, uv0), 0.0, 0.0));
    }
};

/// The layered two-directional blend: the four UV sets as they are, then the
/// first transform on both, the second and third on uv0, the third on uv1.
public struct VatLayered2Uvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(float4(uv0, 0.0, 0.0));
        o.setTexcoord8(float4(uv1, 0.0, 0.0));
        o.setTexcoord9(float4(v.texcoord2().xy, 0.0, 0.0));
        o.setTexcoord10(float4(v.texcoord3().xy, 0.0, 0.0));
        o.setTexcoord11(vertex::uvPair(0, uv0, 0, uv1));
        o.setTexcoord12(vertex::uvPair(1, 2, uv0));
        o.setTexcoord13(float4(uvTransform(2, uv1), 0.0, 0.0));
    }
};

/// `IGC_opaque_pbr_rbd_vat`: the actors' routing, with uv2 and uv3 as they are
/// at TEXCOORD10 and 11.
public struct VatActorUvs<let kNormal : int, let kCount : int> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        ActorUvs<kNormal, kCount>.vertex(v, o);
        o.setTexcoord10(float4(v.texcoord2().xy, 0.0, 0.0));
        o.setTexcoord11(float4(v.texcoord3().xy, 0.0, 0.0));
    }
};
