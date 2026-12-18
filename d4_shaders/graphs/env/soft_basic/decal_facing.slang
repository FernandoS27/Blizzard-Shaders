// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// How the soft surfaces' template (the game's `ps_graph_decal`) encodes RT1.xy: as the
// G-buffer's (interfaces/facing.slang), with the unit normal's z kept above -0.99 first.

#include "prelude.slangh"

namespace diablo4::softdecal
{
/// The lowest z the decal template lets into the spheremap.
public static const float kSpheremapFloorZ = -0.99;

/// The spheremap of the unit @p v, its z floored.
public float2 flooredSpheremap(float3 v) { return spheremap(float3(v.xy, max(v.z, kSpheremapFloorZ))); }
} // namespace diablo4::softdecal

/// No back face is turned.
public struct DecalFacingNone : IFacing
{
    public static float2 encode(float3 normal, Interpolants i) { return softdecal::flooredSpheremap(normalize(normal)); }
};

/// A back face is turned when the draw is two-sided (CBAppearance's flag).
public struct DecalFacingTwoSided : IFacing
{
    public static float2 encode(float3 normal, Interpolants i)
    {
        float3 v = normalize(normal);
        bool front = i.isFrontFace() || (appearance::flags() & appearance::kTwoSided) == 0u;
        return softdecal::flooredSpheremap(front ? v : -v);
    }
};

/// A back face is always turned (`_doublesided`).
public struct DecalFacingAlways : IFacing
{
    public static float2 encode(float3 normal, Interpolants i)
    {
        float3 v = normalize(normal);
        return softdecal::flooredSpheremap(i.isFrontFace() ? v : -v);
    }
};
