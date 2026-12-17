// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Houdini's vertex animation textures: the frames' layout and playhead, and a
// piece's rotation, pivot and move, which the env and VFX halves read too.

#include "prelude.slangh"

namespace diablo4::vat
{
/// The bounds' embedded values are ×100, rounded to a tenth of the rounding.
static const float kEmbedScale = 100.0;
static const float kRoundingScale = 0.1;
/// The playhead: 30 frames a second, a frame's margin, and where it holds short of
/// either end without looping.
public static const float kFramesPerSecond = 30.0;
public static const float kFrameMargin = 0.01;
public static const float kPlayheadFirst = 0.001;
public static const float kPlayheadLast = 0.9999;
/// Where uv2.y says the pivot is packed as a direction and a distance.
static const float kPivotPackedFloor = 0.02;
/// Texture 149's w ×4: the dropped lane below the point, the scale above it.
static const float kLaneScale = 4.0;
/// The textures are in centimetres, the mesh in metres.
public static const float kToCentimetres = 100.0;
public static const float kToMetres = 0.01;
/// A vertex whose uv1.y reaches this is hidden [inferred].
public static const float kHiddenRow = 0.9;

/// Last frame's age: CBAppearance 5.x back by CBStatic 1.y [inferred: the
/// frame's time step], not before 0.
float lastAge() { return max(appearance::age() - scene::deltaTime(), 0.0); }

/// A value Houdini's exporter embeds in the mesh's bounds [inferred]: the bound
/// ×100, rounded to EmbeddedDataRounding.
[ForceInline]
float embedded(float bound)
{
    float rounding = mat(VertAnimVATEmbeddedDataRounding);
    return round((bound * kEmbedScale) * (1.0 / rounding)) * (rounding * kRoundingScale);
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
    vertex::vatPositionMap.GetDimensions(texWidth, texHeight);
    Layout layout;
    layout.width = (x + 1.0) - ceil(x);
    layout.height = 1.0 - (ceil(y) - y);
    layout.frames = round(float(int(texHeight)) * layout.height) / round((ceil(z) - z) * kEmbedScale);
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
    float rate = speed() * (kFramesPerSecond / (layout.frames - kFrameMargin));
    float at = min(mat(VertAnimVATStartFrame) / layout.frames + rate * age, mat(VertAnimVATEndFrame) / layout.frames);
    float played = matOn(VertAnimVATUseLoopingPlayback) ? at : min(max(at, kPlayheadFirst), kPlayheadLast);
    return matOn(VertAnimVATUseAutoPlayback) ? frac(played) * layout.frames : min(mat(VertAnimVATStartFrame), layout.frames);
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

float4 position(float2 uv) { return vertex::vatPositionMap.SampleLevel(d4Sampler0, uv, 0.0); }

float4 rotationTexel(float2 uv) { return vertex::vatRotationMap.SampleLevel(d4Sampler0, uv, 0.0); }

/// Which lane of a quaternion a rotation texel dropped, to be rebuilt.
enum DroppedLane
{
    W = 0,
    X = 1,
    Z = 2,
    Y = 3,
}

/// A unit quaternion from three of its lanes (@p lanes.xyz), the fourth rebuilt;
/// @p dropped (texture 149's w ×4, rounded down) is the DroppedLane.
[ForceInline]
float4 rotation(float4 lanes, float dropped)
{
    float rest = sqrt(((1.0 - lanes.x * lanes.x) - lanes.y * lanes.y) - lanes.z * lanes.z);
    if (dropped == DroppedLane.X)
        return float4(-rest, lanes.y, lanes.z, -lanes.x);
    if (dropped == DroppedLane.Z)
        return float4(lanes.x, lanes.y, -rest, -lanes.z);
    if (dropped == DroppedLane.Y)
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
    return abs(uv2.y) > kPivotPackedFloor ? pivot : float3(uv2.x, uv3.y, uv3.x);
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
        piece.q = rotation(rotationTexel(frames.uvA), floor(at.w * kLaneScale));
        piece.at = at.xyz;
        piece.step = float3(0.0, 0.0, 0.0);
        piece.scale = matOn(VertAnimVATUseAnimatedScales) ? (1.0 - frac(at.w * kLaneScale)) * scaleBase() : 1.0;
        return piece;
    }
    float4 atA = position(frames.uvA), atB = position(frames.uvB);
    float4 rotA = rotationTexel(frames.uvA);
    float4 quatA = rotation(rotA, floor(atA.w * kLaneScale));
    float4 quatB = rotation(rotationTexel(frames.uvB), floor(atB.w * kLaneScale));
    // The first frame's rotation w [inferred]: the angle to the second (its
    // fraction, times the blend) and, by its sign, which way round.
    float angle = abs(rotA.w);
    float toward = rotA.w > 0.0 ? 1.0
                 : rotA.w == 0.0 ? 0.0  // an angle, not a switch
                 : -1.0;
    float part = frac(angle * frames.t);
    float4 slerp = normalize((sin((frac(angle) - part) * 0.5) * quatA + (quatB * toward) * sin(part * 0.5)) /
                             sin(frac(angle) * 0.5));
    piece.q = rotA.w == 0.0 ? quatA : slerp;  // an angle, not a switch
    piece.at = atA.xyz;
    piece.step = (atB.xyz - atA.xyz) * frames.t;
    float keepA = 1.0 - frac(atA.w * kLaneScale), keepB = 1.0 - frac(atB.w * kLaneScale);
    piece.scale = matOn(VertAnimVATUseAnimatedScales) ? ((keepB - keepA) * frames.t + keepA) * scaleBase() : 1.0;
    return piece;
}

/// @p position moved by the piece: to where the texture puts it, plus its offset from
/// the pivot turned and scaled. A vertex whose uv1.y reaches 0.9 is pulled in
/// by its own position instead [inferred: the hidden pieces].
[ForceInline]
float3 rigidMove<F : IFrames>(VertexIn v, Piece piece, float3 position)
{
    float3 turned = turn(piece.q, (position.yxz - pivot(v)) * kToCentimetres);
    float3 move = piece.at - position.yxz * kToCentimetres;
    if (F.blended())
        move = move + piece.step;
    move = move + piece.scale * turned;
    move = v.texcoord1().y >= kHiddenRow ? -position : move;
    return move.yxz * kToMetres + position;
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
