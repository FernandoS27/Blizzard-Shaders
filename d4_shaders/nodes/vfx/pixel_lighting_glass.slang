// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The glass's light (V5 round 5, fork G: `igc_glass`, `igc_glass_actor`, `igc_fluid_test`):
// actorlight's lights and reflections under the dimming lights, pixellight's ambient
// (nodes/vfx/actor_lighting.slang), the emission where the form has one, and where the glass
// is clear the probes' light along the view ray refracted into it (refractlight::refracted,
// nodes/vfx/pixel_lighting_refracted.slang), by a translucency per channel.

#include "prelude.slangh"

namespace diablo4::glasslight
{
/// @p light by @p translucency and the frame's transmission, each channel's product in the
/// order the game's compiler gave it (refractlight::transmitted's, per channel).
float3 transmitted(float3 light, float3 translucency)
{
    float scale = scene::transmissionScale();
    return float3((light.x * translucency.x) * scale, (light.y * translucency.y) * scale,
                  (scale * translucency.z) * light.z);
}

/// The pixel lit as actorlight::shadeDimmed's (the dimming lights weigh the lights and
/// reflections), its emission (scaled by the frame's) only where @p emissive; then, where
/// @p refracts is 1, the probes' light through the pixel along the refracted ray by
/// @p translucency.
public float3 shade(pixellight::Pixel px, float3 emission, bool emissive, float3 translucency, float refracts,
                    SamplerState cubeSampler)
{
    float3 color = actorlight::reflected(px, vertexlight::dimming(px.P), cubeSampler) + pixellight::ambient(px);
    if (emissive)
        color = color + emission * scene::emissionScale();
    if (refracts > 0.5)
    {
        float2 fadeWithDepth = scene::probeDepthFade();
        float depthFade = saturate(fadeWithDepth.x * px.P.z + fadeWithDepth.y);
        color = color + transmitted(refractlight::refracted(px, cubeSampler, depthFade), translucency);
    }
    return color;
}
} // namespace diablo4::glasslight
