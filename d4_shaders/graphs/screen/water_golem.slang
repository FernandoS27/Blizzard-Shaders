// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// How the water golem (`procgen_water_golem`; the later passes, fork B) moves the scene: pass 1
// smears it (layer 23) and pass 2 pushes it (layer 4). Its colour is graphs/water/golem.slang.
// Root: roots/vfx/screen_vector_ps.slang.

#include "prelude.slangh"
__include "graphs/screen/apparition_blur";

/// Where the golem's vertex programs leave the mesh's own point, before the noise and the pose
/// move it, and the blur's fresnel.
struct GolemScreenLayout
{
    [ForceInline] static float3 meshPoint(Interpolants i) { return i.texcoord7().xyz; }
    [ForceInline] static float fresnel(Interpolants i) { return i.texcoord9().x; }
};

namespace diablo4::water
{
/// The golem's smear, by its point and Water Golem Motion Blur Intensity.
static const float kGolemSmear = 3.0;
/// The push's map lies over the screen: a step of the view's slope (its y over its depth) is this
/// much of the map's v, on a screen 1.6 times as wide as it is high.
static const float kGolemScreenRise = 1.6;
static const float kGolemWarpRise = 3.2;
/// How far the warp bends the push's UV, and it falls half a tile a second.
static const float kGolemWarp = 0.05;

/// Where mesh point @p p stands along the longest side of the golem's bounds, as a share of it.
float golemAlong(float3 p)
{
    float3 size = actor::boundsMax().xyz - actor::boundsMin().xyz;
    float longest = max(max(size.x, size.y), size.z);
    float3 axis = select(size < longest, float3(0.0, 0.0, 0.0), float3(1.0, 1.0, 1.0));
    return dot(p, axis) / longest;
}
} // namespace diablo4::water

/// The apparitions' smear (graphs/screen/apparition_blur.slang) for the golem: about the mesh's
/// origin, where the noise, the feet and the vertex's fresnel show, the feet being the low end of
/// whichever side is the longest.
public struct WaterGolemBlur : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 p = GolemScreenLayout.meshPoint(i);
        float feet = smoothCurve(saturate((water::golemAlong(p) - apparition::kFeetHeight) * -apparition::kInvFeetHeight));
        float shown = feet + mat(WaterGolemFresnelMotionBlurIntensity) * GolemScreenLayout.fresnel(i);
        float2 uv = scene::screenFromPixel(i.position().xy) + scene::time() * apparition::kNoiseDrift;
        float noise = sampleMap(vfx::apparitionNoiseMap, uv).x;
        return float4(((p * water::kGolemSmear) * (noise + shown)) * mat(WaterGolemMotionBlurIntensity), max(shown, noise));
    }
};

/// The golem's push: a map over the screen, bent by a noise that falls down it, on its mask, less
/// the higher on the golem.
public struct WaterGolemPush : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        // The game goes through the world and back.
        float3 v = mul(scene::view(), float4(worldPosition(i), 1.0)).xyz;
        float2 slope = v.xy / v.z;
        float2 warpAt = float2(1.0 - slope.x, (slope.y * water::kGolemWarpRise + 1.0) - scene::time() * 0.5);
        float2 warp = sampleMap(vfx::golemWarpMap, warpAt).xy * water::kGolemWarp;
        float2 uv = uvTransform(0, warp + float2(0.5 - slope.x * 0.5, slope.y * water::kGolemScreenRise + 0.5));
        float mask = sampleMap(vfx::golemPushMask, uv).x;
        float3 push = sampleMap(vfx::golemPushMap, uv).xyz;
        float height = boundsUvw(GolemScreenLayout.meshPoint(i)).z;
        return float4(mat(PostFxDistritonStrength) * push, mask - mask * height);
    }
};
