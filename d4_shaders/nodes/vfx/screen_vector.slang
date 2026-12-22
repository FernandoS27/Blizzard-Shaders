// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// What the effects that move the scene share (graphs/screen/): the push a distortion takes from
// a surface, and the smear a blur takes along one.

#include "prelude.slangh"

namespace diablo4::vfx
{
/// Where a sphere map is read for the view-space normal @p viewNormal.
public float2 sphereMapUv(float3 viewNormal) { return viewNormal.xy * 0.5 + 0.5; }

/// The bend of the sphere map (`vfx::distortionSphereMap`) where the view-space normal points on
/// it, -1..1.
public float3 sphereBend(Interpolants i)
{
    return toSigned(sampleMap(distortionSphereMap, sphereMapUv(i.viewNormal())).xyz);
}

/// The rim of a shell seen from either face: Fresnel Distortion Power on how far the interpolated
/// normal, not brought back to unit length, turns from the eye.
public float distortionRim(Interpolants i)
{
    float facing = abs(dot(normalize(-i.viewPosition()), i.viewNormal()));
    return powExp2(1.0 - facing, mat(FresnelDistortionPower));
}

/// The push of distortion map @p map at @p uv through @p mapSampler, by its U and V strengths.
public float2 mapPush(Texture2D<float4> map, SamplerState mapSampler, float2 uv, float2 strength)
{
    return strength * toSigned(sampleMapWith(map, mapSampler, uv).xy);
}

/// Distortion maps 1 and 2, each by its own U and V strengths.
public float2 mapPush1(float2 uv)
{
    return mapPush(distortionMap1, vfxNoiseSampler, uv, float2(mat(UVDistortion1UStrength), mat(UVDistortion1VStrength)));
}
public float2 mapPush2(float2 uv)
{
    return mapPush(distortionMap2, vfxNoiseSampler, uv, float2(mat(UVDistortion2UStrength), mat(UVDistortion2VStrength)));
}

/// How far the scene lies behind this pixel.
public float gapBehind(Interpolants i) { return forward::depthGap(i.viewPosition().z, i.position().xy); }

/// What is left of a surface where it meets the scene: it fades in over Alpha Soft Distance.
public float softEdge(Interpolants i) { return forward::softFade(gapBehind(i), mat(AlphaSoftDistance)); }

/// How hard an actor's distortion pushes: Distortion Multiplier by the actor's own strength, the
/// second of its values @p values (IVfxActor).
public float distortionStrength(float3 values) { return mat(DistortionMultiplier) * values.y; }

/// The push @p push of a surface at view-space z @p viewZ: a farther surface covers less of the
/// screen, so it moves the scene by less; the draw's @p fade takes it out.
public float3 pushAtDepth(float3 push, float viewZ, float fade) { return (push / -viewZ) * fade; }

/// The motion that smears the scene along the view-space @p direction, Motion Blur Intensity
/// long. The screen's v runs down as the view's y runs up; the smear runs both ways, so the pair
/// is negated whole.
public float2 smearAlong(float3 direction)
{
    return float2(-(direction.x * mat(MotionBlurIntensity)), direction.y * mat(MotionBlurIntensity));
}
} // namespace diablo4::vfx
