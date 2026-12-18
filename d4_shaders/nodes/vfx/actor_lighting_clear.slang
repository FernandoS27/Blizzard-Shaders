// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The lit transparent model surfaces' light (nodes/vfx/actor_lighting.slang) in a program that
// binds no shadow map and no cloud shadow (V5 round 3, fork L2: `resurrect_playerGhost`): every
// shadow 1, the clouds' cap on the sun's and the directional lights' 1, and the shadowed points
// and spots lit as their unshadowed kinds.

#include "prelude.slangh"

namespace diablo4::actorlight
{
/// lights with no shadow map and no cloud shadow, every light weighed by @p occlusion.
pixellight::LightTerms clearLights(pixellight::Pixel px, float occlusion)
{
    float3 P = px.P;
    frame::ForwardLightCounts count = frame::forwardLightCounts();
    pixellight::Shadows s = simplelight::unshadowed();
    float open = min(occlusion, 1.0);
    float epsilon = actor::effectSoftFalloff() > 0.0 ? vertexlight::kSoftFalloffEpsilon : vertexlight::kFalloffEpsilon;
    pixellight::LightTerms o;
    o.diffuse = 0.0;
    o.specular = 0.0;
    if (count.sun != 0)
        o = pixellight::directionalLight(px, frame::kForwardSunRow, open);
    for (int i = 0; i < count.directional && i < 32; i++)
    {
        int row = frame::forwardDirectionalRow(i);
        o.add(pixellight::directionalLight(px, row, open), vertexlight::lightRegion(row, P));
    }
    for (int i = 0; i < count.shadowedDirectional && i < 2; i++)
    {
        int row = frame::forwardShadowedDirectionalRow(i);
        o.add(pixellight::directionalLight(px, row, s.directional[i] * occlusion), vertexlight::lightRegion(row, P));
    }
    for (int i = 0; i < count.spherePoint && i < 32; i++)
        o.add(pixellight::pointLight(px, frame::forwardPointRow(i), true, true, occlusion, epsilon));
    for (int i = count.spherePoint; i < count.point && i < 32; i++)
        o.add(pixellight::pointLight(px, frame::forwardPointRow(i), false, true, occlusion, epsilon));
    for (int i = 0; i < count.shadowedSpherePoint && i < 4; i++)
        o.add(pixellight::pointLight(px, frame::forwardShadowedPointRow(i), true, true, occlusion, epsilon));
    for (int i = count.shadowedSpherePoint; i < count.shadowedPoint && i < 4; i++)
        o.add(pixellight::pointLight(px, frame::forwardShadowedPointRow(i), false, true, occlusion, epsilon));
    for (int i = 0; i < count.sphereSpot && i < 32; i++)
        o.add(spotLight(px, frame::forwardSpotRow(i), true, occlusion, epsilon));
    for (int i = count.sphereSpot; i < count.spot && i < 32; i++)
        o.add(spotLight(px, frame::forwardSpotRow(i), false, occlusion, epsilon));
    for (int i = 0; i < count.shadowedSphereSpot && i < 4; i++)
        o.add(spotLight(px, frame::forwardShadowedSpotRow(i), true, occlusion, epsilon));
    for (int i = count.shadowedSphereSpot; i < count.shadowedSpot && i < 4; i++)
        o.add(spotLight(px, frame::forwardShadowedSpotRow(i), false, occlusion, epsilon));
    if (count.capsule > 0)
        o.add(capsuleLight(px, occlusion, epsilon));
    return o;
}

/// reflected's lights and reflections, the lights clearLights'.
float3 clearReflected(pixellight::Pixel px, float occlusion, SamplerState cubeSampler)
{
    pixellight::LightTerms l = clearLights(px, occlusion);
    float2 fadeWithDepth = scene::probeDepthFade();
    float depthFade = saturate(fadeWithDepth.x * px.P.z + fadeWithDepth.y);
    float3 R = -reflect(px.V, px.N);
    float mip = px.roughness * kCubeRoughestMip;
    float3 specColor = pixellight::splitSum(px);
    float3 global = probeColor(pass85, cubeSampler, pixellight::toWorld(R), mip, occlusion, specColor);
    float3 local = global;
    int probes = frame::forwardLightCounts().localProbes;
    if (probes > 0)
        local = localProbe(pass146, cubeSampler, 0, px, normalize(R), mip, occlusion, specColor, local);
    if (probes > 1)
        local = localProbe(pass147, cubeSampler, 1, px, normalize(R), mip, occlusion, specColor, local);
    return ((l.diffuse + l.specular) + local) + (global - local) * depthFade;
}

/// shade with no shadow map and no cloud shadow.
public float3 shadeClear(pixellight::Pixel px, float ao, float3 emission, SamplerState cubeSampler)
{
    return clearReflected(px, occlusion(ao, px.P), cubeSampler) +
           (emission * scene::emissionScale() + pixellight::ambient(px)) * ao;
}
} // namespace diablo4::actorlight
