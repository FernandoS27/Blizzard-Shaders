// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The `_vertanim_noise` wind and its packed UV pairs, shared by the props, the
// hollow, VFX and IGC shaders.

#include "prelude.slangh"

namespace diablo4::vertex
{
/// The wind's nudge off zero before its direction is made unit.
static const float kWindNudge = 0.01;
} // namespace diablo4::vertex

/// What the noise takes as the tangent when the material moves along it: the
/// skinned one (this frame's or last frame's palette), or the stream's where
/// the object has no bones.
public interface IWindNoiseFrame
{
    static float3 tangent(VertexIn v, bool last);
}

/// Transform @p transform on the UV set a `zSwitch UVsets` value picks: 0 uv0, 1 uv1, any other none.
[ForceInline]
float2 windNoiseUv(VertexIn v, float set, int transform)
{
    return set == UvSet.First ? uvTransform(transform, v.texcoord0().xy)
         : set == UvSet.Second ? uvTransform(transform, v.texcoord1().xy)
         : float2(0.0, 0.0);
}

/// The `_vertanim_noise` graph's wind. Two noises (texture 100 through
/// transform kNoise4, 99 through kNoise3) multiplied, with contrast, move the
/// vertex between a low and a high offset, masked by texture 108 (through
/// kMask). Both sit a reach either side of the material's offset (World X..Z,
/// carried from the world into the object unless zSwitch Actor Offset Space is
/// 1) pushed downwind; the reach runs along the move direction: (1) the
/// tangent, (2) the vertex colour, (0 and any other) the normal. "Clamp Min to
/// 0" puts the low end at the vertex itself.
public struct VertexWindNoise<F : IWindNoiseFrame, let kNoise4 : int, let kNoise3 : int, let kMask : int> : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        windNoiseDisplace<WindNoiseDrawSpace>(v, F.tangent(v, last), normal, kNoise4, kNoise3, kMask, position);
    }
};

/// VertexWindNoise on the instance stream (the VFX actors' `_vertexAnim` forms): the world's
/// vectors turned into the object by the instance's rows.
public struct VfxInstanceWindNoise<let kNoise4 : int, let kNoise3 : int, let kMask : int> : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        windNoiseDisplace<WindNoiseInstanceSpace>(v, v.tangent().xyz, normal, kNoise4, kNoise3, kMask, position);
    }
};

/// Where the wind's world vectors (the material's offset, the world's wind) turn into the
/// object.
public interface IWindNoiseSpace
{
    static float3 toObject(VertexIn v, float3 world);
}

/// The draw's rotation from the world.
public struct WindNoiseDrawSpace : IWindNoiseSpace
{
    public static float3 toObject(VertexIn v, float3 world) { return mul(draw::objectFromWorldRotation(), world); }
};

/// An instance's normal rows (TEXCOORD13..15), the world's vector on their left.
public struct WindNoiseInstanceSpace : IWindNoiseSpace
{
    public static float3 toObject(VertexIn v, float3 world)
    {
        return mul(world, float3x3(v.texcoord13().xyz, v.texcoord14().xyz, v.texcoord15().xyz));
    }
};

/// VertexWindNoise's move of @p position in space S, @p tangent the move direction where the
/// material moves along the tangent.
void windNoiseDisplace<S : IWindNoiseSpace>(VertexIn v, float3 tangent, float3 normal, int noise4, int noise3, int mask,
                                            inout float3 position)
{
    float3 offset = float3(mat(WorldXOffsetVertexAnim), mat(WorldYOffsetVertexAnim), mat(WorldZOffsetVertexAnim));
    offset = mat(ZSwitchActorOffsetSpace) == OffsetSpace.Object ? offset : S.toObject(v, offset);
    float2 wind = normalize(S.toObject(v, scene::worldWind()) + vertex::kWindNudge).xy * mat(WindDirectionOffsetMetersVertexAnim);
    float3 centre = float3(offset.xy + wind, offset.z);

    float mode = mat(VertexMoveDirection);
    float3 dir = mode == MoveDirection.Normal ? normal
               : mode == MoveDirection.Tangent ? tangent
               : mode == MoveDirection.VertexColor ? v.color0().xyz * 2.0 - 1.0
               : normal;
    float3 reach = dir * mat(VertexNormalOffsetIntensityVertexAnimation);
    float3 low = matOn(VertexNormalClampMinTo0VertexAnim) ? float3(0.0, 0.0, 0.0) : centre - reach;

    float noise = saturate((vertex::noise4Map.SampleLevel(d4Sampler1, windNoiseUv(v, mat(ZSwitchUVsetsNoise4), noise4), 0.0).x *
                            mat(NoiseMultiplyContrastFactorVertexAnimation)) *
                           vertex::noise3Map.SampleLevel(d4Sampler1, windNoiseUv(v, mat(ZSwitchUVsetsNoise3), noise3), 0.0).x);
    float windMask = vertex::maskMap.SampleLevel(d4Sampler0, windNoiseUv(v, mat(ZSwitchUVsetsMask1), mask), 0.0).x;
    position = (((centre + reach) - low) * noise + low) * windMask + position;
}

/// The interpolants by index for the loops below. The case list (and its default) is
/// these programs' own: where dxc keeps a loop rolled, the switch stays in the program.
[ForceInline]
void windNoiseSetTexcoord(inout Interpolants o, int index, float4 value)
{
    switch (index)
    {
    case 8: o.setTexcoord8(value); break;
    case 9: o.setTexcoord9(value); break;
    case 10: o.setTexcoord10(value); break;
    case 11: o.setTexcoord11(value); break;
    case 12: o.setTexcoord12(value); break;
    case 13: o.setTexcoord13(value); break;
    case 14: o.setTexcoord14(value); break;
    case 15: o.setTexcoord15(value); break;
    case 16: o.setTexcoord16(value); break;
    case 17: o.setTexcoord17(value); break;
    case 18: o.setTexcoord18(value); break;
    case 19: o.setTexcoord19(value); break;
    case 20: o.setTexcoord20(value); break;
    default: o.setTexcoord21(value); break;
    }
}

/// Pair @p pair of a packed list: the uv1 pairs sit at the set bits of @p uv1At,
/// the k-th of them taking the transform in bits 5k.. of @p uv1Of; the others
/// take the uv0 transforms in order.
[ForceInline]
float2 windNoisePair(VertexIn v, int pair, int uv1At, int uv1Of)
{
    int before = int(countbits(uint(uv1At) & ((1u << uint(pair)) - 1u)));
    if (((uv1At >> pair) & 1) != 0)
        return uvTransform((uv1Of >> (5 * before)) & 31, v.texcoord1().xy);
    return uvTransform(pair - before, v.texcoord0().xy);
}

/// @p count pairs, two to an interpolant from TEXCOORD @p first (an odd count's last lanes 0).
[ForceInline]
void windNoisePairs(VertexIn v, inout Interpolants o, int first, int count, int uv1At, int uv1Of)
{
    for (int j = 0; j < count; j += 2)
    {
        float2 second = j + 1 < count ? windNoisePair(v, j + 1, uv1At, uv1Of) : float2(0.0, 0.0);
        windNoiseSetTexcoord(o, first + j / 2, float4(windNoisePair(v, j, uv1At, uv1Of), second));
    }
}

/// What a noise routing writes before its pairs.
public interface IWindNoiseRaw
{
    static void raw(VertexIn v, inout Interpolants o);
}
