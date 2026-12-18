// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The simple light under an occlusion (V5 round 5, fork T1; `monster_transparent`): the dimmed
// diffuse of the fog actors (simplelight::diffuseDimmed, nodes/vfx/simple_translucent.slang), the
// dimming lights taking over from the AO, with the metal pixel's SH ambient and the emission
// under the AO.

#include "prelude.slangh"

namespace diablo4::simplelight
{
/// The pixel at view point @p P, unit normal @p N, of @p albedo and @p metal, lit under shadows
/// @p s: the lights dimmed by the least of @p ao and what the dimming lights leave; @p emission
/// on the albedo and the SH ambient, both under @p ao; before the fog.
float3 shadeOccluded(float3 P, float3 N, float3 albedo, float metal, float emission, float ao, pixellight::Shadows s)
{
    float epsilon = actor::effectSoftFalloff() > 0.0 ? vertexlight::kSoftFalloffEpsilon : vertexlight::kFalloffEpsilon;
    pixellight::Pixel px = pixellight::pixel(P, N, normalize(-P), albedo, metal, 1.0);
    // The game's dimming starts from the AO; the AO is saturated, so its least is the same.
    float3 front = diffuseDimmed(P, N, s, epsilon, min(ao, vertexlight::dimming(P)));
    return ((albedo * emission) * scene::emissionScale() + pixellight::ambient(px)) * ao +
           (front * albedo) * scene::diffuseScale();
}
} // namespace diablo4::simplelight
