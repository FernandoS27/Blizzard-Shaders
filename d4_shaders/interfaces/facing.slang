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

implementing d4_shaders;

public interface IFacing
{
    /// RT1.xy of the unnormalised view-space normal @p n.
    static float2 encode(float3 n, D4Interpolants i);
}

float2 d4Spheremap(float3 n) { return n.xy / sqrt(n.z * 8.0 + 8.0) + 0.5; }

/// A back face is turned when the draw is two-sided (CBAppearance's flag).
public struct FacingTwoSided : IFacing
{
    public static float2 encode(float3 n, D4Interpolants i)
    {
        float3 v = normalize(n);
        bool front = i.isFrontFace() || (d4AppearanceFlags() & 2u) == 0u;
        return d4Spheremap(front ? v : -v);
    }
};

/// A back face is always turned (`_doublesided`).
public struct FacingAlways : IFacing
{
    public static float2 encode(float3 n, D4Interpolants i)
    {
        float3 v = normalize(n);
        return d4Spheremap(i.isFrontFace() ? v : -v);
    }
};

/// No back face is turned.
public struct FacingNone : IFacing
{
    public static float2 encode(float3 n, D4Interpolants i)
    {
        float r = rsqrt(dot(n, n));
        return float2(n.x * r, n.y * r) / sqrt(n.z * 8.0 * r + 8.0) + 0.5;
    }
};
