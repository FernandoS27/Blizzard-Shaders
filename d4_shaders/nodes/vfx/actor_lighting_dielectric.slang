// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The lit transparent surfaces' occluded light (nodes/vfx/actor_lighting.slang) on a dielectric
// of Metalness 0 at any roughness (V5 round 3, fork L6): the scenes' banners and the other env
// surfaces without a metal map, whose programs fold the 4% specular colour into the lights as
// dielectriclight's are (nodes/vfx/pixel_lighting_dielectric_dimmed.slang). The ambient occlusion,
// capped by the dimming lights, weighs every light and reflection; it alone the ambient.

#include "prelude.slangh"

namespace diablo4::actordielectric
{
/// The lights and the probes' reflections under @p occlusion, in actorlight::reflected's sum.
float3 reflected(pixellight::Pixel px, float occlusion, SamplerState cubeSampler, float epsilon)
{
    pixellight::Shadows s = pixellight::shadows(px);
    pixellight::LightTerms l = dielectriclight::occludedLights(px, s, occlusion, epsilon);
    float2 fadeWithDepth = scene::probeDepthFade();
    float depthFade = saturate(fadeWithDepth.x * px.P.z + fadeWithDepth.y);
    float3 R = -reflect(px.V, px.N);
    float mip = px.roughness * kCubeRoughestMip;
    float3 specColor = pixellight::splitSum(px);
    float3 global = actorlight::probeColor(pass85, cubeSampler, pixellight::toWorld(R), mip, occlusion, specColor);
    float3 local = global;
    int probes = frame::forwardLightCounts().localProbes;
    if (probes > 0)
        local = actorlight::localProbe(pass146, cubeSampler, 0, px, normalize(R), mip, occlusion, specColor, local);
    if (probes > 1)
        local = actorlight::localProbe(pass147, cubeSampler, 1, px, normalize(R), mip, occlusion, specColor, local);
    return ((l.diffuse + l.specular) + local) + (global - local) * depthFade;
}

/// The pixel of a Metalness 0 surface in @p albedo lit before the fog: the lights and the
/// reflections under the occlusion of @p ao (capped by the dimming lights), then the SH ambient
/// under @p ao; no emission.
public float3 shade(pixellight::Pixel px, float3 albedo, float ao, SamplerState cubeSampler, float epsilon)
{
    float3 ambient = albedo * roughlight::kRestOverPi * ao * vertexlight::shAmbient(px.N) * scene::diffuseScale() *
                     scene::ambientScale();
    return reflected(px, actorlight::occlusion(ao, px.P), cubeSampler, epsilon) + ambient;
}
} // namespace diablo4::actordielectric
