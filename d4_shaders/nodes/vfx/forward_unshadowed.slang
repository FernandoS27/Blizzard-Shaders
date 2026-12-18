// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The lit particle's vertex light without the shadow maps (V5 round 2, fork F): the
// environment's `_noShadow` particles light by the same lists as vertexlight::particleLighting,
// each shadowed light whole, no clouds, and local lights kept finite by 1.

#include "prelude.slangh"

namespace diablo4::vertexlight
{
/// The lights at view point @p c on view-space normal @p n, given what the shadows @p s leave of
/// each shadowed light, the sun's @p sun, the clouds' cap @p clouds and the dimming lights' @p left;
/// local lights in front kept finite by @p epsilon. front.w is left 0 for the caller.
Lighting particleLights(float3 c, float3 n, Shadows s, float sun, float clouds, float left, float epsilon)
{
    frame::ForwardLightCounts count = frame::forwardLightCounts();
    const int sunRow = frame::kForwardSunRow;

    float3 front = 0.0;
    if (count.sun != 0)
        front = saturate(dot(n, -frame::directionalLightDirection(sunRow))) * kInvPi * sun *
                frame::directionalLightColor(sunRow).xyz * clouds;
    for (int i = 0; i < count.directional && i < 32; i++)
    {
        int row = frame::forwardDirectionalRow(i);
        front = frame::directionalLightColor(row).xyz * (saturate(dot(n, -frame::directionalLightDirection(row))) * kInvPi) *
                    clouds + front;
    }
    for (int i = 0; i < count.shadowedDirectional && i < 2; i++)
    {
        int row = frame::forwardShadowedDirectionalRow(i);
        front = frame::directionalLightColor(row).xyz * (saturate(dot(n, -frame::directionalLightDirection(row))) * kInvPi) *
                    s.directional[i] * clouds + front;
    }
    for (int i = 0; i < count.point && i < 32; i++)
    {
        int row = frame::forwardPointRow(i);
        LocalLight l = pointLight(row, c, epsilon);
        front = saturate(dot(n, l.L)) * kInvPi * (l.falloff * left) * frame::pointLightColor(row).xyz + front;
    }
    for (int i = 0; i < count.shadowedPoint && i < 4; i++)
    {
        int row = frame::forwardShadowedPointRow(i);
        LocalLight l = pointLight(row, c, epsilon);
        front = saturate(dot(n, l.L)) * kInvPi * (l.falloff * left) * frame::pointLightColor(row).xyz * s.point[i] + front;
    }
    for (int i = 0; i < count.spot && i < 32; i++)
    {
        int row = frame::forwardSpotRow(i);
        LocalLight l = spotLight(row, c, epsilon);
        front = frame::spotLightColor(row).xyz * (saturate(dot(n, l.L)) * kInvPi * left) * l.falloff + front;
    }
    for (int i = 0; i < count.shadowedSpot && i < 4; i++)
    {
        int row = frame::forwardShadowedSpotRow(i);
        LocalLight l = spotLight(row, c, epsilon);
        front = frame::spotLightColor(row).xyz * (saturate(dot(n, l.L)) * kInvPi * left) * l.falloff * s.spot[i] + front;
    }
    if (count.capsule != 0)
    {
        LocalLight l = capsuleLight(698, c, epsilon);
        front = saturate(dot(n, l.L)) * kInvPi * (l.falloff * left) * frame::capsuleLightColor().xyz + front;
    }

    float3 back = 0.0;
    for (int i = 0; i < count.directional && i < 32; i++)
    {
        int row = frame::forwardDirectionalRow(i);
        back = lightRegion(row, c) * kInvPi * through(n, -frame::directionalLightDirection(row), kThroughScale) *
                   frame::directionalLightColor(row).xyz + back;
    }
    for (int i = 0; i < count.spot && i < 32; i++)
    {
        int row = frame::forwardSpotRow(i);
        LocalLight l = spotLight(row, c, kSoftFalloffEpsilon);
        back = through(n, l.L, kThroughScale) * kInvPi * frame::spotLightColor(row).xyz * l.falloff + back;
    }
    for (int i = 0; i < count.point && i < 32; i++)
    {
        int row = frame::forwardPointRow(i);
        LocalLight l = pointLight(row, c, kSoftFalloffEpsilon);
        back = through(n, l.L, kThroughScale) * kInvPi * l.falloff * frame::pointLightColor(row).xyz + back;
    }
    if (count.sun != 0)
        back = sun * kInvPi * through(n, -frame::directionalLightDirection(sunRow), kThroughScale) *
                   frame::directionalLightColor(sunRow).xyz + back;
    for (int i = 0; i < count.shadowedDirectional && i < 2; i++)
    {
        int row = frame::forwardShadowedDirectionalRow(i);
        back = lightRegion(row, c) * kInvPi * through(n, -frame::directionalLightDirection(row), kThroughScale) *
                   frame::directionalLightColor(row).xyz * s.directional[i] + back;
    }
    for (int i = 0; i < count.shadowedPoint && i < 4; i++)
    {
        int row = frame::forwardShadowedPointRow(i);
        LocalLight l = pointLight(row, c, kSoftFalloffEpsilon);
        back = through(n, l.L, kThroughScale) * kInvPi * l.falloff * frame::pointLightColor(row).xyz * s.point[i] + back;
    }
    for (int i = 0; i < count.shadowedSpot && i < 4; i++)
    {
        int row = frame::forwardShadowedSpotRow(i);
        LocalLight l = spotLight(row, c, kSoftFalloffEpsilon);
        back = through(n, l.L, kThroughScale) * kInvPi * frame::spotLightColor(row).xyz * s.spot[i] * l.falloff + back;
    }

    Lighting o;
    o.front = float4(shAmbient(n) * kInvPi * scene::diffuseScale() * scene::ambientScale() + scene::diffuseScale() * front, 0.0);
    o.back = back;
    return o;
}

/// The light at a particle of object-space centre @p centre on view-space normal @p n with no
/// shadow maps: every shadowed light whole, no clouds, and front.w 1.
public Lighting particleLightingUnshadowed(float3 centre, float3 n)
{
    Shadows s;
    s.sun = 1.0;
    s.clouds = 1.0;
    s.directional[0] = 1.0;
    s.directional[1] = 1.0;
    s.point[0] = 1.0;
    s.point[1] = 1.0;
    s.point[2] = 1.0;
    s.point[3] = 1.0;
    s.spot[0] = 1.0;
    s.spot[1] = 1.0;
    s.spot[2] = 1.0;
    s.spot[3] = 1.0;
    float3 c = vertex::applyRows(draw::worldView(), centre).xyz;
    Lighting o = particleLights(c, n, s, 1.0, 1.0, 1.0, kSoftFalloffEpsilon);
    o.front.w = 1.0;
    return o;
}
} // namespace diablo4::vertexlight
