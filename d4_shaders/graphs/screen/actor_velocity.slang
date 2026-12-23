// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The solid actors' motion blur (pass 1 on layer 23; the later blur passes, fork B): the scene
// smeared by the actor's own motion over the screen (nodes/vfx/screen_motion.slang). Their colour
// is pass 0's, in the G-buffer. Root: roots/vfx/screen_vector_ps.slang.

#include "prelude.slangh"

/// The `_motionBlur` actors: the actor's motion in UV, Motion Blur Intensity of it, all over it;
/// with kRemote, less as a remote player's effects fade (Remote Player Alpha Fade Value).
public struct ActorVelocityBlur<let kRemote : bool> : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 moved = gbuffer::screenMotion(i.viewPosition(), i.prevClip());
        float intensity = kRemote ? mat(MotionBlurIntensity) * mat(RemotePlayerAlphaFadeValue) : mat(MotionBlurIntensity);
        return float4((intensity * vfx::kUvFromNdc) * moved, 0.0, 1.0);
    }
};

/// `vfx_actor_unique_inferno`, `_zeal_afterimage`: the ghosts' long streak, up to Motion Blur
/// Intensity Max. Its low end is 0, so the actor only smears the scene as it moves right or down.
public struct ActorAfterimageBlur : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 streak = (mat(MotionBlurIntensity) * vfx::kGhostStreak) * gbuffer::screenMotion(i.viewPosition(), i.prevClip());
        return float4(max(min(float3(streak, 0.0), mat(MotionBlurIntensityMax)), 0.0), 1.0);
    }
};
