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

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

// Texture 150, the rotation [inferred from its reads]; 149 is the vertex rig's
// role (actor_vanim.slang), here the position.
#ifndef D4_T_tex150
#define D4_T_tex150 t0
#endif
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_T_tex150, 1)]]
#endif
Texture2D<float4> tex150 : register(D4_T_tex150);

namespace diablo4::vat
{
/// Last frame's age: CBAppearance 5.x back by CBStatic 1.y [inferred: the
/// frame's time step], not before 0.
float lastAge() { return max(appearance::age() - gStatic[1].y, 0.0); }

/// A value Houdini's exporter embeds in the mesh's bounds [inferred]: the bound
/// ×100, rounded to EmbeddedDataRounding.
[ForceInline]
float embedded(float bound)
{
    float rounding = mat(VertAnimVATEmbeddedDataRounding);
    return round((bound * 100.0) * (1.0 / rounding)) * (rounding * 0.100000001);
}

/// Where the frames sit, from the bounds' minimum: the share of the textures'
/// width the columns fill (from x's fraction), of their height the frames fill
/// (from y's), and how many frames: those rows over a frame's (z's way up to
/// the next whole number, ×100).
struct Layout
{
    float width;
    float height;
    float frames;
};

[ForceInline]
Layout layout()
{
    float4 bounds = actor::boundsMin();
    float x = embedded(bounds.x), y = embedded(bounds.y), z = embedded(bounds.z);
    uint texWidth, texHeight;
    tex149.GetDimensions(texWidth, texHeight);
    Layout layout;
    layout.width = (x + 1.0) - ceil(x);
    layout.height = 1.0 - (ceil(y) - y);
    layout.frames = round(float(int(texHeight)) * layout.height) / round((ceil(z) - z) * 100.0);
    return layout;
}

/// The material's playback speed, over its frame skip.
float speed() { return mat(VertAnimVATPlaybackSpeed) * (1.0 / mat(VertAnimVATFrameSkip)); }

/// The playhead at @p age, in frames: from the start frame at the speed, 30
/// frames a second, up to the end frame, looped or held short of either end.
/// Without auto playback it stands at the start frame.
[ForceInline]
float playhead(Layout layout, float age)
{
    float rate = speed() * (30.0 / (layout.frames - 0.00999999978));
    float at = min(mat(VertAnimVATStartFrame) / layout.frames + rate * age, mat(VertAnimVATEndFrame) / layout.frames);
    float played = mat(VertAnimVATUseLoopingPlayback) > 0.5 ? at : min(max(at, 0.00100000005), 0.999899983);
    return mat(VertAnimVATUseAutoPlayback) > 0.5 ? frac(played) * layout.frames : min(mat(VertAnimVATStartFrame), layout.frames);
}

/// The vertex's texel in frame @p frame: its column at uv1.x, its row uv1.y (by
/// the frame skip) into the frame's band.
[ForceInline]
float2 uv(VertexIn v, Layout layout, float frame)
{
    float2 uv1 = v.texcoord1().xy;
    return float2(layout.width * uv1.x,
                  (mat(VertAnimVATFrameSkip) * uv1.y +
                   ((1.0 / layout.frames) * layout.frames) * fmod(frame / layout.frames, 1.0)) * layout.height);
}

/// The two frames the playhead at @p age stands between: the one before the
/// frame it is in (not before 0) and that frame, and how far it is from the first.
struct Frames
{
    float2 uvA, uvB;
    float t;
};

[ForceInline]
Frames frames(VertexIn v, float age)
{
    Layout layout = layout();
    float head = playhead(layout, age);
    float frame = floor(head);
    Frames frames;
    frames.uvA = uv(v, layout, max(frame - 1.0, 0.0));
    frames.uvB = uv(v, layout, frame);
    frames.t = frac(head);
    return frames;
}

float4 position(float2 uv) { return tex149.SampleLevel(d4Sampler0, uv, 0.0); }
float4 rotationTexel(float2 uv) { return tex150.SampleLevel(d4Sampler0, uv, 0.0); }

/// A unit quaternion from three of its lanes (@p lanes.xyz), the fourth rebuilt;
/// @p dropped (texture 149's w ×4, rounded down) says which lane was dropped.
[ForceInline]
float4 rotation(float4 lanes, float dropped)
{
    float rest = sqrt(((1.0 - lanes.x * lanes.x) - lanes.y * lanes.y) - lanes.z * lanes.z);
    if (dropped == 1.0)
        return float4(-rest, lanes.y, lanes.z, -lanes.x);
    if (dropped == 2.0)
        return float4(lanes.x, lanes.y, -rest, -lanes.z);
    if (dropped == 3.0)
        return float4(lanes.x, -rest, lanes.z, -lanes.y);
    return float4(lanes.xyz, rest);
}

/// @p vec turned by the unit quaternion @p quat.
float3 turn(float4 quat, float3 vec)
{
    float3 inner = cross(quat.xyz, vec) + quat.w * vec;
    return 2.0 * cross(quat.xyz, inner) + vec;
}

/// One of the two 13-bit halves of a float split across two UV lanes [inferred]:
/// @p value's bits cut to a half's sign, low exponent bits and mantissa, shifted up 3.
uint halfBits(float value)
{
    uint bits = asuint(value);
    uint exponent = ((bits >> 13) & 0x3FC00u) - 0x1C000u;
    return ((exponent | (bits >> 16)) & 0x8000u) | (((exponent | ((bits >> 13) & 0x3FEu)) << 2) & 0x7FF8u);
}

/// The piece's pivot, in the textures' axes [inferred from its use]: where
/// |uv2.y| passes 0.02, the direction (uv2.x, uv3.x, the rest) at the distance
/// uv2.y and uv3.y carry between them (under |uv3.y| 2, that distance as z);
/// else uv2.x, uv3.y and uv3.x as they are.
[ForceInline]
float3 pivot(VertexIn v)
{
    float2 uv2 = v.texcoord2().xy, uv3 = v.texcoord3().xy;
    float far = asfloat((halfBits(uv2.y) << 16) | (halfBits(uv3.y) << 3));
    float3 along = float3(far * uv2.x, far * uv3.x, sqrt((1.0 - uv3.x * uv3.x) - uv2.x * uv2.x) * far);
    float3 pivot = abs(uv3.y) >= 2.0 ? along : float3(uv2.x, uv3.x, far);
    return abs(uv2.y) > 0.0199999996 ? pivot : float3(uv2.x, uv3.y, uv3.x);
}

/// How many frames a VAT reads: one, or two blended (the permutation's).
public interface IFrames
{
    static bool blended();
}

/// The animated scale's base: 1 over 1 less the fraction of the bounds' maximum
/// z [inferred: the largest scale, embedded].
float scaleBase()
{
    float top = embedded(actor::boundsMax().z);
    return 1.0 / ((1.0 - top) + floor(top));
}

/// A rigid piece at one time: its rotation and scale, where the texture puts it,
/// and (two frames) the blend's way on to the second frame.
struct Piece
{
    float4 q;
    float scale;
    float3 at;
    float3 step;
};

[ForceInline]
Piece piece<F : IFrames>(VertexIn v, float age)
{
    Frames frames = frames(v, age);
    Piece piece;
    if (!F.blended())
    {
        float4 at = position(frames.uvA);
        piece.q = rotation(rotationTexel(frames.uvA), floor(at.w * 4.0));
        piece.at = at.xyz;
        piece.step = float3(0.0, 0.0, 0.0);
        piece.scale = mat(VertAnimVATUseAnimatedScales) > 0.5 ? (1.0 - frac(at.w * 4.0)) * scaleBase() : 1.0;
        return piece;
    }
    float4 atA = position(frames.uvA), atB = position(frames.uvB);
    float4 rotA = rotationTexel(frames.uvA);
    float4 quatA = rotation(rotA, floor(atA.w * 4.0));
    float4 quatB = rotation(rotationTexel(frames.uvB), floor(atB.w * 4.0));
    // The first frame's rotation w [inferred]: the angle to the second (its
    // fraction, times the blend) and, by its sign, which way round.
    float angle = abs(rotA.w);
    float toward = rotA.w > 0.0 ? 1.0
                 : rotA.w == 0.0 ? 0.0
                 : -1.0;
    float part = frac(angle * frames.t);
    float4 slerp = normalize((sin((frac(angle) - part) * 0.5) * quatA + (quatB * toward) * sin(part * 0.5)) /
                             sin(frac(angle) * 0.5));
    piece.q = rotA.w == 0.0 ? quatA : slerp;
    piece.at = atA.xyz;
    piece.step = (atB.xyz - atA.xyz) * frames.t;
    float keepA = 1.0 - frac(atA.w * 4.0), keepB = 1.0 - frac(atB.w * 4.0);
    piece.scale = mat(VertAnimVATUseAnimatedScales) > 0.5 ? ((keepB - keepA) * frames.t + keepA) * scaleBase() : 1.0;
    return piece;
}

/// @p position moved by the piece: to where the texture puts it, plus its offset from
/// the pivot turned and scaled. A vertex whose uv1.y reaches 0.9 is pulled in
/// by its own position instead [inferred: the hidden pieces].
[ForceInline]
float3 rigidMove<F : IFrames>(VertexIn v, Piece piece, float3 position)
{
    float3 turned = turn(piece.q, (position.yxz - pivot(v)) * 100.0);
    float3 move = piece.at - position.yxz * 100.0;
    if (F.blended())
        move = move + piece.step;
    move = move + piece.scale * turned;
    move = v.texcoord1().y >= 0.899999976 ? -position : move;
    return move.yxz * 0.00999999978 + position;
}

/// What a rigid VAT does to the moved position afterwards.
public interface ISettle
{
    static float3 settle(VertexIn v, float3 position);
}

/// Half of a unit quaternion's turned x axis less the axis (and its z axis
/// below), as the game's compiler left x + 2 q × (q × x + w x).
float3 halfAxisX(float4 q) { return cross(q.xyz, float3(q.w, q.z, -q.y)); }
float3 halfAxisZ(float4 q) { return cross(q.xyz, float3(q.y, -q.x, q.w)); }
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

/// The soft body: each vertex moved by its texel's position; its tangent and
/// normal the rotation's x and z axes. A vertex whose uv1.y reaches 0.9 goes to
/// the origin. Last frame's position is this frame's stepped back along the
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
        position = v.texcoord1().y >= 0.899999976 ? float3(0.0, 0.0, 0.0) : at.yxz * 0.00999999978 + position;
    }

    public static float3 last(VertexIn v, float3 position, float3 lastPose)
    {
        vat::Frames frames = vat::frames(v, appearance::age());
        float3 back = vat::position(frames.uvA).xyz - vat::position(frames.uvB).xyz;
        return (vat::speed() * 0.00499999989) * back.yxz + position;
    }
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
        o.setTexcoord10(float4(uvTransform(0, uv0), uvTransform(1, uv1)));
        o.setTexcoord11(float4(uvTransform(0, uv1), uvTransform(2, uv0)));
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
        o.setTexcoord8(float4(uvTransform(0, uv0), uvTransform(1, uv1)));
        o.setTexcoord9(float4(uvTransform(0, uv1), uvTransform(2, uv0)));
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
        o.setTexcoord11(float4(uvTransform(0, uv0), uvTransform(0, uv1)));
        o.setTexcoord12(float4(uvTransform(1, uv0), uvTransform(2, uv0)));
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
