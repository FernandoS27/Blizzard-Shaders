// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The wobbling layered rock's distortion and blur (`scene_def_gbuff_layered_2_directional_blend_
// vertAnim_wobble_distanceRender_distortion`, passes 2 and 3 on layers 4 and 23; the later blur
// and distortion passes, fork A): a warp map laid across the piece moves the scene in a ring about
// the player. Its surface is pass 0's, EnvLayered2DistanceRender (graphs/env/layered/detail.slang).
// Root: roots/vfx/screen_vector_ps.slang.

#include "prelude.slangh"

namespace diablo4::wobbleRing
{
/// The distortion's warp drifts this far a second, along both its axes.
static const float kWarpDrift = 0.25;

/// How far the pixel lies from the player as Distance Type asks: on the screen, or in the world,
/// its height left out by Ignore Z For Distance Render. env::distanceRender measures the same.
float playerDistance(Interpolants i)
{
    float3 player = scene::playerPosition();
    float3 world = worldPosition(i);
    float dx = world.x - player.x, dy = world.y - player.y;
    float dz = (scene::inverseView()[2].w - player.z) + viewToWorld(i.viewPosition()).z;
    float flat = dx * dx + dy * dy;
    float inWorld = matOn(IgnoreZForDistanceRender) ? sqrt(flat) : sqrt(flat + dz * dz);
    float2 screen = scene::screenFromPixel(i.position().xy) - scene::playerScreenPosition();
    return mat(DistanceType) == FadeDistance.Screen ? sqrt(screen.x * screen.x + screen.y * screen.y) : inWorld;
}

/// How much of the ring shows @p distance from the player: in from PostFX Distance Min to Max, out
/// again from PostFX Falloff Min to Max.
float coverage(float distance)
{
    float outside = saturate((distance - mat(PostFXDistanceMin)) / (mat(PostFXDistanceMax) - mat(PostFXDistanceMin)));
    float beyond = saturate((distance - mat(PostFXFalloffMin)) / (mat(PostFXFalloffMax) - mat(PostFXFalloffMin)));
    return smoothCurve(outside) - smoothCurve(beyond);
}
} // namespace diablo4::wobbleRing

/// Where the ring's warp map is read and how hard it moves the scene, from the mesh point's xy
/// @p at along the view's axes.
public interface IWobbleRingWarp
{
    static float2 uv(float2 at);
    static float strength();
}

/// Pass 2, the distortion: tiled every two metres and drifting, by Post Distortion Global Strength.
public struct WobbleRingDistortion : IWobbleRingWarp
{
    public static float2 uv(float2 at) { return scene::time() * wobbleRing::kWarpDrift + at * 0.5; }
    public static float strength() { return mat(PostDistortionGlobalStrength); }
};

/// Pass 3, the blur: through the map's own transform, by Motion Blur Strength.
public struct WobbleRingBlur : IWobbleRingWarp
{
    public static float2 uv(float2 at) { return uvTransform(0, at); }
    public static float strength() { return mat(MotionBlurStrength); }
};

/// The warp map as a vector, -1..1, by W's strength, over the ring about the player.
public struct WobbleRing<W : IWobbleRingWarp> : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 at = mul((float3x3)scene::view(), ObjectLayout.objectPos(i).xyz).xy;
        float3 warp = toSigned(sampleMap(vfx::wobbleWarpMap, W.uv(at)).xyz);
        return float4(W.strength() * warp, wobbleRing::coverage(wobbleRing::playerDistance(i)));
    }
};
