// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The lit flipbook's vertex light (V5 round 2, fork U): vertexlight::particleLighting with its
// local lights in front always kept finite by 1, as where appearance::particleSoftFalloff is on.
// The light lists are vertexlight::particleLights (nodes/vfx/forward_unshadowed.slang).

#include "prelude.slangh"

namespace diablo4::vertexlight
{
/// The shadows' averages over the nine points about object-space centre @p centre.
Shadows particleShadows(float3 centre)
{
    Shadows s;
    s.sun = 0.0;
    s.clouds = 0.0;
    s.directional[0] = 0.0;
    s.directional[1] = 0.0;
    s.point[0] = 0.0;
    s.point[1] = 0.0;
    s.point[2] = 0.0;
    s.point[3] = 0.0;
    s.spot[0] = 0.0;
    s.spot[1] = 0.0;
    s.spot[2] = 0.0;
    s.spot[3] = 0.0;
    [loop]
    for (int k = 0; k < 9; k++)
        addShadows(kSampleOffsets[k] * kSampleSpread + centre, s);
    return s;
}

/// particleLighting<Dimmed> at @p centre on view-space normal @p n, the local lights in front
/// kept finite by kSoftFalloffEpsilon whatever the appearance says.
public Lighting particleLightingSoft<let Dimmed : bool>(float3 centre, float3 n)
{
    Shadows s = particleShadows(centre);
    float3 c = vertex::applyRows(draw::worldView(), centre).xyz;
    float sun = scene::sunShadowFloor() * (1.0 - s.sun) + s.sun;
    float left = Dimmed ? dimming(c) : 1.0;
    Lighting o = particleLights(c, n, s, sun, min(left, s.clouds), left, kSoftFalloffEpsilon);
    o.front.w = min(1.0, s.clouds) * sun;
    return o;
}
} // namespace diablo4::vertexlight
