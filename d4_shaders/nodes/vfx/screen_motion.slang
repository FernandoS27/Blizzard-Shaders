// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// What the actors' motion blur passes make of a surface's move over the screen since last frame
// (layer 23; gbuffer::screenMotion, which the G-buffer packs as its velocity).

#include "prelude.slangh"

namespace diablo4::vfx
{
/// The screen's UV from NDC: half as wide, and its v runs down.
public static const float2 kUvFromNdc = float2(0.5, -0.5);
/// A ghost's smear is this many times its motion (800 times it in UV), so nearly any motion
/// reaches the material's maximum.
public static const float2 kGhostStreak = float2(400.0, -400.0);

/// A ghost's smear: its motion by kGhostStreak and Ghost Motion Blur Intensity, by the @p shown
/// of its albedo, held to Ghost Motion Blur Intensity Max either way.
public float3 ghostStreak(Interpolants i, float shown)
{
    float2 streak = ((mat(GhostMotionBlurIntensity) * kGhostStreak) * gbuffer::screenMotion(i.viewPosition(), i.prevClip())) * shown;
    float longest = mat(GhostMotionBlurIntensityMax);
    return max(min(float3(streak, 0.0), longest), -longest);
}
} // namespace diablo4::vfx
