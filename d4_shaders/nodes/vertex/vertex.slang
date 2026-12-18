// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex template's pieces, in the order the game's compiler left them.

#include "prelude.slangh"

namespace diablo4::vertex
{
/// The wind noise's rates per axis, spread by VertAnimVariety from a base, and the
/// frequencies of its second harmonic.
public static const float3 kWindRateSpread = float3(0.993104, 0.960435, 0.04640299);
public static const float3 kWindRateBase = float3(0.006896, 0.039565, 0.953597);
public static const float3 kWindHarmonics = float3(0.2068908, 1.1869621, 2.860791);
/// The game's rounded sixth and third, not 1/6 and 1/3.
static const float kWindHarmonicShare = 0.166667;
static const float kWindWaveShare = 0.333333;

/// The wind's noise: a third of its @p waves' energy and a sixth of its harmonics'.
public float windNoise(float3 waves, float3 harmonics)
{
    return dot(harmonics, harmonics) * kWindHarmonicShare + dot(waves, waves) * kWindWaveShare;
}

/// Two of the material's UV transforms of @p uv in one interpolant: @p first's
/// in xy, @p second's in zw.
[ForceInline]
public float4 uvPair(int first, int second, float2 uv)
{
    return float4(uvTransform(first, uv), uvTransform(second, uv));
}

/// The same pair over two UV sets: @p first of @p firstUv, @p second of @p secondUv.
[ForceInline]
public float4 uvPair(int first, float2 firstUv, int second, float2 secondUv)
{
    return float4(uvTransform(first, firstUv), uvTransform(second, secondUv));
}

/// The wind's amplitude: VertAnimNoiseAmpl, toward VertAnimNoiseAmplDistanced by
/// @p near where the material scales it by the player's proximity.
public float windAmplitude(float near)
{
    return matOn(VertAnimNoiseAmplProximity)
               ? (mat(VertAnimNoiseAmplDistanced) - mat(VertAnimNoiseAmpl)) * near + mat(VertAnimNoiseAmpl)
               : mat(VertAnimNoiseAmpl);
}

/// Row r of view · [world; 0 0 0 1]: the translation's add comes last.
public float4 composeRow(float4 viewRow, float4 world0, float4 world1, float4 world2)
{
    float4 row = mul(viewRow.xyz, float3x4(world0, world1, world2));
    row.w = row.w + viewRow.w;
    return row;
}

/// One affine @p row applied to a point.
public float applyRow(float4 row, float3 position)
{
    return row.w + mad(row.z, position.z, mad(row.y, position.y, row.x * position.x));
}

/// Each of @p rows applied to a point by applyRow.
public float3 applyRows(float3x4 rows, float3 position)
{
    return float3(applyRow(rows[0], position), applyRow(rows[1], position), applyRow(rows[2], position));
}

public float4 applyRows(float4x4 rows, float3 position)
{
    return float4(applyRow(rows[0], position), applyRow(rows[1], position), applyRow(rows[2], position),
                  applyRow(rows[3], position));
}

/// Where world point @p world falls on the force sim's map: its projection's rows applied one by one.
[ForceInline] public float2 forceSimUv(float3 world)
{
    return float2(applyRow(appearance::forceSimRow(0), world), applyRow(appearance::forceSimRow(1), world)) /
           applyRow(appearance::forceSimRow(3), world);
}

/// The appearance's box in world space: its centre through the world rows, and
/// its radius at the largest of their scales.
public float4 boxInWorld(float4 world0, float4 world1, float4 world2)
{
    float3 center = appearance::center();
    float largest = max(dot(world0.xyz, world0.xyz), max(dot(world1.xyz, world1.xyz), dot(world2.xyz, world2.xyz)));
    return float4(applyRow(world0, center), applyRow(world1, center), applyRow(world2, center),
                  sqrt(largest) * appearance::radius());
}

/// @p direction at unit length, or zero where it has no length to speak of.
public float3 unitOrZero(float3 direction)
{
    float len = sqrt(direction.x * direction.x + direction.y * direction.y + direction.z * direction.z);
    return len > kFloatEpsilon ? direction / len : float3(0.0, 0.0, 0.0);
}

/// The tangent the template passes on, and the bitangent's sign, flipped for
/// a mirrored draw.
public float4 tangentOut(float3 t, float w)
{
    float sign = (appearance::flags() & appearance::kMirrored) != 0u ? -1.0 : 1.0;
    return float4(unitOrZero(t), sign * w);
}

/// Last frame's clip x, y and w of a point in last frame's view space.
public float4 prevClip(float3 prevViewPos)
{
    float4x4 prevProj = scene::prevProjection();
    return float4(applyRow(prevProj[0], prevViewPos), applyRow(prevProj[1], prevViewPos),
                  applyRow(prevProj[3], prevViewPos), 0.0);
}

/// The draw's fade, in the colour after the vertex colour where the graph
/// passes one (the slot then declares COLOR1).
public void setFade(inout Interpolants o, float fade)
{
#ifdef D4_IO_AT_COLOR1
    o.setColor1(float4(fade, 0.0, 0.0, 0.0));
#else
    o.setColor0(float4(fade, 0.0, 0.0, 0.0));
#endif
}

/// Four palette bones blended by weight, each a 3×4 of three rows. The index
/// goes through a float, as the game's does.
public float3x4 blendBones(float4 palette[384], uint4 index, float4 weight)
{
    int4 at = int4(float4(index)) * 3;
    float3x4 b0 = float3x4(palette[at.x], palette[at.x + 1], palette[at.x + 2]);
    float3x4 b1 = float3x4(palette[at.y], palette[at.y + 1], palette[at.y + 2]);
    float3x4 b2 = float3x4(palette[at.z], palette[at.z + 1], palette[at.z + 2]);
    float3x4 b3 = float3x4(palette[at.w], palette[at.w + 1], palette[at.w + 2]);
    return ((b0 * weight.x + b1 * weight.y) + b2 * weight.z) + b3 * weight.w;
}

} // namespace diablo4::vertex

