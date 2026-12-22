// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// pixellight's shading (nodes/vfx/pixel_lighting.slang) with the light the probes send through
// the pixel (V5 round 5, fork T1; `IGC_vfx_actor_transparent_paint_vertexAnim_lit`): the view
// ray refracted into the surface as into glass, read from the probes' cubes behind it.

#include "prelude.slangh"

namespace diablo4::refractlight
{
/// The inverse of glass's index of refraction: how the view ray bends into the surface.
static const float kInvGlassIor = 1.0 / 1.5; // formula

/// How far inside local probe @p j view point @p P is (pixellight::localProbe's fade): a sphere's
/// or a box's, 1 within its inner part, 0 past its edge.
float probeFade(int j, float3 P)
{
    float4 centre = frame::localProbeCentre(j), extent = frame::localProbeExtent(j);
    float inner = extent.x * centre.w;
    float range = extent.x - inner;
    if (frame::localProbeShape(j) == 0)
        return 1.0 - saturate((length(P - centre.xyz) - inner) / range);
    float3 innerBox = float3(inner, extent.y * centre.w, extent.z * centre.w);
    float3 local = vertex::applyRows(frame::localProbeFromView(j), P);
    float3 edge = 1.0 - saturate((abs(local) - innerBox) / float3(range, extent.y - innerBox.y, extent.z - innerBox.z));
    return min(min(edge.x, edge.y), edge.z);
}

/// Cube @p cube's light along @p dir (world, unprojected) at @p mip, by @p weight and the frame's
/// transmission.
float3 cubeThrough(pixellight::ProbeCube cube, SamplerState cubeSampler, float3 dir, float mip, float weight)
{
    return max((weight * cube.SampleLevel(cubeSampler, scene::probeCoord(dir), mip).rgb) * scene::transmissionScale(), 0.0);
}

/// The light through the pixel from the probes behind it: the view ray refracted into it, read
/// from the global probe's cube and over it the local probes' (each by its fade), which give way
/// to it by @p depthFade; each by the split sum's scale plus bias at the refracted ray.
float3 refracted(pixellight::Pixel px, SamplerState cubeSampler, float depthFade)
{
    float3 T = refract(normalize(px.P), px.N, kInvGlassIor);
    float3 dir = pixellight::toWorld(T);
    float mip = px.roughness * kCubeRoughestMip;
    float2 env = pass83.SampleLevel(passSampler1, float2(px.roughness, saturate(dot(T, px.V))), 0.0).xy;
    float weight = env.x + env.y;
    float3 global = cubeThrough(pass85, cubeSampler, dir, mip, weight);
    float3 local = global;
    int probes = frame::forwardLightCounts().localProbes;
    if (probes > 0)
        local = (cubeThrough(pass146, cubeSampler, dir, mip, weight) - local) * probeFade(0, px.P) + local;
    if (probes > 1)
        local = (cubeThrough(pass147, cubeSampler, dir, mip, weight) - local) * probeFade(1, px.P) + local;
    return (global - local) * depthFade + local;
}

/// @p light by @p translucency and the frame's transmission, as the game's compiler ordered each
/// channel's product.
float3 transmitted(float3 light, float translucency)
{
    float scale = scene::transmissionScale();
    return float3((light.x * translucency) * scale, (light.y * translucency) * scale, (scale * translucency) * light.z);
}

/// pixellight::shade's light, then the probes' light through the pixel (refracted) by
/// @p translucency.
public float3 shade(pixellight::Pixel px, float3 emission, float translucency, SamplerState cubeSampler)
{
    pixellight::Shadows s = pixellight::shadows(px);
    pixellight::LightTerms l = pixellight::lights(px, s, pixellight::actorEpsilon());
    float2 fadeWithDepth = scene::probeDepthFade();
    float depthFade = saturate(fadeWithDepth.x * px.P.z + fadeWithDepth.y);
    float3 R = -reflect(px.V, px.N);
    float mip = px.roughness * kCubeRoughestMip;
    float3 specColor = pixellight::splitSum(px);
    float3 global = max(scene::specularScale() * pass85.SampleLevel(cubeSampler, scene::probeCoord(pixellight::toWorld(R)), mip).rgb *
                        specColor, 0.0);
    float3 local = global;
    int probes = frame::forwardLightCounts().localProbes;
    if (probes > 0)
        local = pixellight::localProbe(pass146, cubeSampler, 0, px, normalize(R), mip, specColor, local);
    if (probes > 1)
        local = pixellight::localProbe(pass147, cubeSampler, 1, px, normalize(R), mip, specColor, local);
    float3 color = ((((l.diffuse + l.specular) + local) + (global - local) * depthFade) + pixellight::ambient(px)) +
                   emission * scene::emissionScale();
    return color + transmitted(refracted(px, cubeSampler, depthFade), translucency);
}
} // namespace diablo4::refractlight
