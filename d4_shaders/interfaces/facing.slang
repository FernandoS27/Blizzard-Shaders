// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// How a back face's normal is turned, and with it how the normal is encoded
// into RT1.xy (spheremap: n.xy / sqrt(8 n.z + 8) + 0.5).
//
// Three spellings. Without a flip the game's compiler folded the normalise
// into the encode, (n.z * 8) * rsqrt(n·n), where a flip keeps n.z * rsqrt(n·n)
// apart; the two round differently, so each is its own policy.

#include "prelude.slangh"

public interface IFacing
{
    /// RT1.xy of the unnormalised view-space normal @p normal.
    static float2 encode(float3 normal, Interpolants i);
}

namespace diablo4
{
float2 spheremap(float3 normal) { return normal.xy / sqrt(normal.z * 8.0 + 8.0) + 0.5; }  // formula
} // namespace diablo4

/// A back face is turned when the draw is two-sided (CBAppearance's flag).
public struct FacingTwoSided : IFacing
{
    public static float2 encode(float3 normal, Interpolants i)
    {
        float3 v = normalize(normal);
        bool front = i.isFrontFace() || (appearance::flags() & appearance::kTwoSided) == 0u;
        return spheremap(front ? v : -v);
    }
};

/// A back face is always turned (`_doublesided`).
public struct FacingAlways : IFacing
{
    public static float2 encode(float3 normal, Interpolants i)
    {
        float3 v = normalize(normal);
        return spheremap(i.isFrontFace() ? v : -v);
    }
};

/// No back face is turned.
public struct FacingNone : IFacing
{
    public static float2 encode(float3 normal, Interpolants i)
    {
        float r = rsqrt(dot(normal, normal));
        return float2(normal.x * r, normal.y * r) / sqrt(normal.z * 8.0 * r + 8.0) + 0.5;  // formula
    }
};
