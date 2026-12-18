// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// What the frame's dimming lights leave of the light at a lit polar particle (V5, fork V;
// vertexlight::particleLighting<true>). A dimming light takes light away; the forward pass lays
// each as its lit kind, with its strength (x) and power (w) where that one's colour is
// (types/frame_constants.slang) [inferred: by their reads; writer not traced].

#include "prelude.slangh"

namespace diablo4::vertexlight
{
/// A dimming light takes 3/4 of its falloff by its strength to the 0.33, and leaves at least
/// this of the light.
static const float kDimScale = 0.75;
static const float kDimStrengthPower = 0.33;
static const float kDimFloor = 0.015;

/// What a dimming light of weight @p weight (in a spot's cone, @p cone) leaves, @p strength
/// its strength (x) and power (w).
float dimmed(float weight, float4 strength, float cone = 1.0)
{
    return max(powExp2(1.0 - saturate(weight * powExp2(strength.x, kDimStrengthPower) * cone), strength.w), kDimFloor);
}

/// The light the dimming lights leave at view point @p c: the least any of them leaves.
float dimming(float3 c)
{
    frame::ForwardLightCounts count = frame::forwardLightCounts();
    float left = 1.0;
    for (int i = 0; i < count.dimmingPoint && i < 4; i++)
    {
        int row = frame::forwardDimmingPointRow(i);
        left = min(left, dimmed(pointLight(row, c, kFalloffEpsilon).falloff * kDimScale, frame::pointLightColor(row)));
    }
    if (count.dimmingSpot != 0)
    {
        const int row = frame::kForwardDimmingSpotRow;
        float3 toLight = frame::spotLightPosition(row) - c;
        float dist = length(toLight);
        float4 axis = frame::spotLightAxis(row), cone = frame::spotLightCone(row);
        float f = falloff(brdf::radiusWindow(dist, cone.x), dist, axis.w, frame::spotLightExponent(row), kFalloffEpsilon);
        left = min(left, dimmed(f * kDimScale, frame::spotLightColor(row), spotCone(dot(normalize(toLight), -axis.xyz), cone.z, cone.w)));
    }
    for (int i = 0; i < count.dimmingCapsule && i < 4; i++)
    {
        int row = frame::forwardDimmingCapsuleRow(i);
        float dist = length(capsuleToLight(row, c));
        float bias = frame::capsuleLightBias(row);
        float weight = brdf::radiusWindow(dist, frame::capsuleLightCenter(row).w) * kDimScale *
                       (1.0 / (dist * dist + kFalloffEpsilon + bias * bias));
        left = min(left, dimmed(weight, frame::capsuleLightColor(row)));
    }
    return left;
}
} // namespace diablo4::vertexlight
