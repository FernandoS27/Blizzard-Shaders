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

/// Last frame's age: CBAppearance 5.x back by CBStatic 1.y [inferred: the
/// frame's time step], not before 0.
float d4VatLastAge() { return max(d4AppearanceAge() - gStatic[1].y, 0.0); }

/// A value Houdini's exporter embeds in the mesh's bounds [inferred]: the bound
/// ×100, rounded to EmbeddedDataRounding.
[ForceInline]
float d4VatEmbedded(float bound)
{
    float rounding = mat(VertAnimVATEmbeddedDataRounding);
    return round((bound * 100.0) * (1.0 / rounding)) * (rounding * 0.100000001);
}

/// Where the frames sit, from the bounds' minimum: the share of the textures'
/// width the columns fill (from x's fraction), of their height the frames fill
/// (from y's), and how many frames: those rows over a frame's (z's way up to
/// the next whole number, ×100).
struct D4VatLayout
{
    float width;
    float height;
    float frames;
};

[ForceInline]
D4VatLayout d4VatLayout()
{
    float4 bounds = d4BoundsMin();
    float x = d4VatEmbedded(bounds.x), y = d4VatEmbedded(bounds.y), z = d4VatEmbedded(bounds.z);
    uint w, h;
    tex149.GetDimensions(w, h);
    D4VatLayout l;
    l.width = (x + 1.0) - ceil(x);
    l.height = 1.0 - (ceil(y) - y);
    l.frames = round(float(int(h)) * l.height) / round((ceil(z) - z) * 100.0);
    return l;
}

/// The material's playback speed, over its frame skip.
float d4VatSpeed() { return mat(VertAnimVATPlaybackSpeed) * (1.0 / mat(VertAnimVATFrameSkip)); }

/// The playhead at @p age, in frames: from the start frame at the speed, 30
/// frames a second, up to the end frame, looped or held short of either end.
/// Without auto playback it stands at the start frame.
[ForceInline]
float d4VatPlayhead(D4VatLayout l, float age)
{
    float rate = d4VatSpeed() * (30.0 / (l.frames - 0.00999999978));
    float at = min(mat(VertAnimVATStartFrame) / l.frames + rate * age, mat(VertAnimVATEndFrame) / l.frames);
    float played = mat(VertAnimVATUseLoopingPlayback) > 0.5 ? at : min(max(at, 0.00100000005), 0.999899983);
    return mat(VertAnimVATUseAutoPlayback) > 0.5 ? frac(played) * l.frames : min(mat(VertAnimVATStartFrame), l.frames);
}

/// The vertex's texel in frame @p frame: its column at uv1.x, its row uv1.y (by
/// the frame skip) into the frame's band.
[ForceInline]
float2 d4VatUv(D4VertexIn v, D4VatLayout l, float frame)
{
    float2 uv1 = v.texcoord1().xy;
    return float2(l.width * uv1.x, (mat(VertAnimVATFrameSkip) * uv1.y +
                                    ((1.0 / l.frames) * l.frames) * fmod(frame / l.frames, 1.0)) * l.height);
}

/// The two frames the playhead at @p age stands between: the one before the
/// frame it is in (not before 0) and that frame, and how far it is from the first.
struct D4VatFrames
{
    float2 uvA, uvB;
    float t;
};

[ForceInline]
D4VatFrames d4VatFrames(D4VertexIn v, float age)
{
    D4VatLayout l = d4VatLayout();
    float head = d4VatPlayhead(l, age);
    float frame = floor(head);
    D4VatFrames f;
    f.uvA = d4VatUv(v, l, max(frame - 1.0, 0.0));
    f.uvB = d4VatUv(v, l, frame);
    f.t = frac(head);
    return f;
}

float4 d4VatPosition(float2 uv) { return tex149.SampleLevel(d4Sampler0, uv, 0.0); }
float4 d4VatRotationTexel(float2 uv) { return tex150.SampleLevel(d4Sampler0, uv, 0.0); }

/// A unit quaternion from three of its lanes (@p r.xyz), the fourth rebuilt;
/// @p dropped (texture 149's w ×4, rounded down) says which lane was dropped.
[ForceInline]
float4 d4VatRotation(float4 r, float dropped)
{
    float rest = sqrt(((1.0 - r.x * r.x) - r.y * r.y) - r.z * r.z);
    if (dropped == 1.0)
        return float4(-rest, r.y, r.z, -r.x);
    if (dropped == 2.0)
        return float4(r.x, r.y, -rest, -r.z);
    if (dropped == 3.0)
        return float4(r.x, -rest, r.z, -r.y);
    return float4(r.xyz, rest);
}

/// @p x turned by the unit quaternion @p q.
float3 d4VatTurn(float4 q, float3 x)
{
    float3 t = cross(q.xyz, x) + q.w * x;
    return 2.0 * cross(q.xyz, t) + x;
}

/// One of the two 13-bit halves of a float split across two UV lanes [inferred]:
/// @p f's bits cut to a half's sign, low exponent bits and mantissa, shifted up 3.
uint d4VatHalfBits(float f)
{
    uint x = asuint(f);
    uint e = ((x >> 13) & 0x3FC00u) - 0x1C000u;
    return ((e | (x >> 16)) & 0x8000u) | (((e | ((x >> 13) & 0x3FEu)) << 2) & 0x7FF8u);
}

/// The piece's pivot, in the textures' axes [inferred from its use]: where
/// |uv2.y| passes 0.02, the direction (uv2.x, uv3.x, the rest) at the distance
/// uv2.y and uv3.y carry between them (under |uv3.y| 2, that distance as z);
/// else uv2.x, uv3.y and uv3.x as they are.
[ForceInline]
float3 d4VatPivot(D4VertexIn v)
{
    float2 uv2 = v.texcoord2().xy, uv3 = v.texcoord3().xy;
    float far = asfloat((d4VatHalfBits(uv2.y) << 16) | (d4VatHalfBits(uv3.y) << 3));
    float3 along = float3(far * uv2.x, far * uv3.x, sqrt((1.0 - uv3.x * uv3.x) - uv2.x * uv2.x) * far);
    float3 pivot = abs(uv3.y) >= 2.0 ? along : float3(uv2.x, uv3.x, far);
    return abs(uv2.y) > 0.0199999996 ? pivot : float3(uv2.x, uv3.y, uv3.x);
}

/// How many frames a VAT reads: one, or two blended (the permutation's).
public interface ID4VatFrames
{
    static bool blended();
}

public struct VatOneFrame : ID4VatFrames
{
    public static bool blended() { return false; }
};

public struct VatTwoFrames : ID4VatFrames
{
    public static bool blended() { return true; }
};

/// The animated scale's base: 1 over 1 less the fraction of the bounds' maximum
/// z [inferred: the largest scale, embedded].
float d4VatScaleBase()
{
    float top = d4VatEmbedded(d4BoundsMax().z);
    return 1.0 / ((1.0 - top) + floor(top));
}

/// A rigid piece at one time: its rotation and scale, where the texture puts it,
/// and (two frames) the blend's way on to the second frame.
struct D4VatPiece
{
    float4 q;
    float scale;
    float3 at;
    float3 step;
};

[ForceInline]
D4VatPiece d4VatPiece<F : ID4VatFrames>(D4VertexIn v, float age)
{
    D4VatFrames f = d4VatFrames(v, age);
    D4VatPiece s;
    if (!F.blended())
    {
        float4 at = d4VatPosition(f.uvA);
        s.q = d4VatRotation(d4VatRotationTexel(f.uvA), floor(at.w * 4.0));
        s.at = at.xyz;
        s.step = float3(0.0, 0.0, 0.0);
        s.scale = mat(VertAnimVATUseAnimatedScales) > 0.5 ? (1.0 - frac(at.w * 4.0)) * d4VatScaleBase() : 1.0;
        return s;
    }
    float4 atA = d4VatPosition(f.uvA), atB = d4VatPosition(f.uvB);
    float4 rotA = d4VatRotationTexel(f.uvA);
    float4 qA = d4VatRotation(rotA, floor(atA.w * 4.0));
    float4 qB = d4VatRotation(d4VatRotationTexel(f.uvB), floor(atB.w * 4.0));
    // The first frame's rotation w [inferred]: the angle to the second (its
    // fraction, times the blend) and, by its sign, which way round.
    float angle = abs(rotA.w);
    float toward = rotA.w > 0.0 ? 1.0 : (rotA.w == 0.0 ? 0.0 : -1.0);
    float part = frac(angle * f.t);
    float4 slerp = normalize((sin((frac(angle) - part) * 0.5) * qA + (qB * toward) * sin(part * 0.5)) /
                             sin(frac(angle) * 0.5));
    s.q = rotA.w == 0.0 ? qA : slerp;
    s.at = atA.xyz;
    s.step = (atB.xyz - atA.xyz) * f.t;
    float keepA = 1.0 - frac(atA.w * 4.0), keepB = 1.0 - frac(atB.w * 4.0);
    s.scale = mat(VertAnimVATUseAnimatedScales) > 0.5 ? ((keepB - keepA) * f.t + keepA) * d4VatScaleBase() : 1.0;
    return s;
}

/// @p p moved by the piece: to where the texture puts it, plus its offset from
/// the pivot turned and scaled. A vertex whose uv1.y reaches 0.9 is pulled in
/// by its own position instead [inferred: the hidden pieces].
[ForceInline]
float3 d4VatRigidMove<F : ID4VatFrames>(D4VertexIn v, D4VatPiece s, float3 p)
{
    float3 turned = d4VatTurn(s.q, (p.yxz - d4VatPivot(v)) * 100.0);
    float3 move = s.at - p.yxz * 100.0;
    if (F.blended())
        move = move + s.step;
    move = move + s.scale * turned;
    move = v.texcoord1().y >= 0.899999976 ? -p : move;
    return move.yxz * 0.00999999978 + p;
}

/// What a rigid VAT does to the moved position afterwards.
public interface ID4VatSettle
{
    static float3 settle(D4VertexIn v, float3 p);
}

public struct VatNoSettle : ID4VatSettle
{
    public static float3 settle(D4VertexIn v, float3 p) { return p; }
};

/// `IGC_opaque_pbr_rbd_vat`: the moved position drawn from the bind pose's by
/// how far it went: at half DistPrecision none of the way, from DistPrecision on
/// all of it [inferred: pieces near their rest settle on it].
public struct VatSettleNearBind : ID4VatSettle
{
    public static float3 settle(D4VertexIn v, float3 p)
    {
        float3 bind = v.position().xyz;
        float3 d = bind - p;
        float w = min((sqrt((d.x * d.x + d.y * d.y) + d.z * d.z) * 2.0) / mat(VertAnimVATDistPrecision) - 1.0, 1.0);
        return (p - bind) * w + bind;
    }
};

/// The rigid bodies: each piece turned about its pivot and moved; the normal
/// and tangent turned with it. Last frame's position is last frame's pose
/// moved by the pose of last frame's age.
public struct VatRigid<F : ID4VatFrames, S : ID4VatSettle> : ID4VatAnim
{
    public static bool readsLastPose() { return true; }

    public static void displace(D4VertexIn v, inout float3 p, inout float3 n, inout float3 t)
    {
        D4VatPiece s = d4VatPiece<F>(v, d4AppearanceAge());
        n = normalize(d4VatTurn(s.q, n.yxz)).yxz;
        t = normalize(d4VatTurn(s.q, t.yxz)).yxz;
        p = S.settle(v, d4VatRigidMove<F>(v, s, p));
    }

    public static float3 last(D4VertexIn v, float3 p, float3 lastPose)
    {
        return S.settle(v, d4VatRigidMove<F>(v, d4VatPiece<F>(v, d4VatLastAge()), lastPose));
    }
};

/// Half of a unit quaternion's turned x axis less the axis (and its z axis
/// below), as the game's compiler left x + 2 q × (q × x + w x).
float3 d4VatHalfAxisX(float4 q) { return cross(q.xyz, float3(q.w, q.z, -q.y)); }
float3 d4VatHalfAxisZ(float4 q) { return cross(q.xyz, float3(q.y, -q.x, q.w)); }

/// The soft body: each vertex moved by its texel's position; its tangent and
/// normal the rotation's x and z axes. A vertex whose uv1.y reaches 0.9 goes to
/// the origin. Last frame's position is this frame's stepped back along the
/// frames' difference, by the speed over 200 [inferred: half a frame's motion].
public struct VatSoftBody<F : ID4VatFrames> : ID4VatAnim
{
    public static bool readsLastPose() { return false; }

    public static void displace(D4VertexIn v, inout float3 p, inout float3 n, inout float3 t)
    {
        D4VatFrames f = d4VatFrames(v, d4AppearanceAge());
        float3 cxA = d4VatHalfAxisX(d4VatRotationTexel(f.uvA)), czA = d4VatHalfAxisZ(d4VatRotationTexel(f.uvA));
        float3 at = d4VatPosition(f.uvA).xyz;
        if (!F.blended())
        {
            t = float3(cxA.x * 2.0 + 1.0, cxA.y * 2.0, cxA.z * 2.0);
            n = float3(czA.x * 2.0, czA.y * 2.0, czA.z * 2.0 + 1.0);
        }
        else
        {
            // The axes blended as the game's compiler left them: where an axis
            // lane carries the 1, its whole value; elsewhere the halves, then doubled.
            float3 cxB = d4VatHalfAxisX(d4VatRotationTexel(f.uvB)), czB = d4VatHalfAxisZ(d4VatRotationTexel(f.uvB));
            float xA = cxA.x * 2.0 + 1.0, xB = cxB.x * 2.0 + 1.0;
            float zA = czA.z * 2.0 + 1.0, zB = czB.z * 2.0 + 1.0;
            t = float3((xB - xA) * f.t + xA, ((cxB.y - cxA.y) * f.t + cxA.y) * 2.0, ((cxB.z - cxA.z) * f.t + cxA.z) * 2.0);
            n = float3(((czB.x - czA.x) * f.t + czA.x) * 2.0, ((czB.y - czA.y) * f.t + czA.y) * 2.0, (zB - zA) * f.t + zA);
            at = (d4VatPosition(f.uvB).xyz - at) * f.t + at;
        }
        t = normalize(t).yxz;
        n = normalize(n).yxz;
        p = v.texcoord1().y >= 0.899999976 ? float3(0.0, 0.0, 0.0) : at.yxz * 0.00999999978 + p;
    }

    public static float3 last(D4VertexIn v, float3 p, float3 lastPose)
    {
        D4VatFrames f = d4VatFrames(v, d4AppearanceAge());
        float3 back = d4VatPosition(f.uvA).xyz - d4VatPosition(f.uvB).xyz;
        return (d4VatSpeed() * 0.00499999989) * back.yxz + p;
    }
};

// ---- the routings: which UV set goes where -----------------------------------------

/// `prop_def_gbuff_basic_vertAnim_vat_rigid_body_dynamic`: uv1, uv2 and uv3 as
/// they are, then BlendDirUvs's maps from TEXCOORD10.
public struct VatBasicUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(float4(uv1, 0.0, 0.0));
        o.setTexcoord8(float4(v.texcoord2().xy, 0.0, 0.0));
        o.setTexcoord9(float4(v.texcoord3().xy, 0.0, 0.0));
        o.setTexcoord10(float4(d4UvTransform(0, uv0), d4UvTransform(1, uv1)));
        o.setTexcoord11(float4(d4UvTransform(0, uv1), d4UvTransform(2, uv0)));
        o.setTexcoord12(float4(d4UvTransform(3, uv0), 0.0, 0.0));
    }
};

/// The soft body: uv1 as it is, then BlendDirUvs's maps from TEXCOORD8.
public struct VatSoftUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(float4(uv1, 0.0, 0.0));
        o.setTexcoord8(float4(d4UvTransform(0, uv0), d4UvTransform(1, uv1)));
        o.setTexcoord9(float4(d4UvTransform(0, uv1), d4UvTransform(2, uv0)));
        o.setTexcoord10(float4(d4UvTransform(3, uv0), 0.0, 0.0));
    }
};

/// The layered two-directional blend: the four UV sets as they are, then the
/// first transform on both, the second and third on uv0, the third on uv1.
public struct VatLayered2Uvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        o.setTexcoord7(float4(uv0, 0.0, 0.0));
        o.setTexcoord8(float4(uv1, 0.0, 0.0));
        o.setTexcoord9(float4(v.texcoord2().xy, 0.0, 0.0));
        o.setTexcoord10(float4(v.texcoord3().xy, 0.0, 0.0));
        o.setTexcoord11(float4(d4UvTransform(0, uv0), d4UvTransform(0, uv1)));
        o.setTexcoord12(float4(d4UvTransform(1, uv0), d4UvTransform(2, uv0)));
        o.setTexcoord13(float4(d4UvTransform(2, uv1), 0.0, 0.0));
    }
};

/// `IGC_opaque_pbr_rbd_vat`: the actors' routing, with uv2 and uv3 as they are
/// at TEXCOORD10 and 11.
public struct VatActorUvs<let kNormal : int, let kCount : int> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        ActorUvs<kNormal, kCount>.vertex(v, o);
        o.setTexcoord10(float4(v.texcoord2().xy, 0.0, 0.0));
        o.setTexcoord11(float4(v.texcoord3().xy, 0.0, 0.0));
    }
};
