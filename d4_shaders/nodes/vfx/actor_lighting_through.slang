// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The physically translucent surfaces' light, drawn forward (V5 round 5, fork T1: the scenes'
// and props' `softBlendDithered_physicalTranslucency`): actorlight::shade's (nodes/vfx/
// actor_lighting.slang), and before its ambient the light through the surface from behind, which
// the G-buffer's form leaves to the deferred lights. That light is pixellight::throughLights'
// lights in their order, under the shadows the lights in front see; each wraps n.l on the far
// side, then weighs it by the translucency's strength, what its thickness lets through and the
// frame's transmission.

#include "prelude.slangh"

namespace diablo4::actorlight
{
/// What a thickness t lets through is exp(-t * t / 64): by its log2, this per unit squared.
static const float kThicknessLog2Loss = kNegLog2E / 64.0; // formula

/// The light a surface passes through: its colour (before 1/pi), strength (Translucency Scale
/// Factor between its night and day factors) and thickness.
public struct Through
{
    public float3 color;
    public float strength;
    public float thickness;
};

/// How much of the light from @p toLight passes through @p t to a pixel of normal @p N.
float throughWrap(float3 N, float3 toLight, Through t)
{
    return saturate(dot(-N, toLight) + vertexlight::kThroughWrap) * t.strength *
           exp2(t.thickness * t.thickness * kThicknessLog2Loss) * scene::transmissionScale();
}

/// The light through the pixel from behind under shadows @p s (the shadowed spots' maps without
/// their projected textures): pixellight::throughLights' lights in its order, through @p t.
float3 throughLights(pixellight::Pixel px, pixellight::Shadows s, Through t)
{
    float3 P = px.P, N = px.N;
    float3 tint = t.color * kInvPi;
    frame::ForwardLightCounts count = frame::forwardLightCounts();
    const float soft = vertexlight::kSoftFalloffEpsilon;
    const int sunRow = frame::kForwardSunRow;
    float3 o = 0.0;
    for (int i = 0; i < count.directional && i < 32; i++)
    {
        int row = frame::forwardDirectionalRow(i);
        o = tint * vertexlight::lightRegion(row, P) * frame::directionalLightColor(row).xyz *
                throughWrap(N, -frame::directionalLightDirection(row), t) + o;
    }
    for (int i = 0; i < count.spot && i < 32; i++)
    {
        int row = frame::forwardSpotRow(i);
        vertexlight::LocalLight l = vertexlight::spotLight(row, P, soft);
        o = tint * throughWrap(N, l.L, t) * frame::spotLightColor(row).xyz * l.falloff + o;
    }
    for (int i = 0; i < count.point && i < 32; i++)
    {
        int row = frame::forwardPointRow(i);
        vertexlight::LocalLight l = vertexlight::pointLight(row, P, soft);
        o = tint * throughWrap(N, l.L, t) * l.falloff * frame::pointLightColor(row).xyz + o;
    }
    if (count.sun != 0)
        o = tint * s.sun * frame::directionalLightColor(sunRow).xyz * throughWrap(N, -frame::directionalLightDirection(sunRow), t) + o;
    for (int i = 0; i < count.shadowedDirectional && i < 2; i++)
    {
        int row = frame::forwardShadowedDirectionalRow(i);
        o = tint * vertexlight::lightRegion(row, P) * frame::directionalLightColor(row).xyz *
                throughWrap(N, -frame::directionalLightDirection(row), t) * s.directional[i] + o;
    }
    for (int i = 0; i < count.shadowedPoint && i < 4; i++)
    {
        int row = frame::forwardShadowedPointRow(i);
        vertexlight::LocalLight l = vertexlight::pointLight(row, P, soft);
        o = tint * throughWrap(N, l.L, t) * l.falloff * frame::pointLightColor(row).xyz * s.point[i] + o;
    }
    for (int i = 0; i < count.shadowedSpot && i < 4; i++)
    {
        int row = frame::forwardShadowedSpotRow(i);
        vertexlight::LocalLight l = vertexlight::spotLight(row, P, soft);
        o = tint * throughWrap(N, l.L, t) * frame::spotLightColor(row).xyz * s.spot[i] * l.falloff + o;
    }
    return o;
}

/// reflected's lights and reflections under shadows @p s the caller holds.
float3 reflectedUnder(pixellight::Pixel px, pixellight::Shadows s, float occlusion, SamplerState cubeSampler)
{
    pixellight::LightTerms l = lights(px, s, occlusion);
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

/// The pixel lit as shade's, with the light through it by @p t between the reflections and the
/// ambient.
public float3 shadeThrough(pixellight::Pixel px, float ao, float3 emission, Through t, SamplerState cubeSampler)
{
    pixellight::Shadows s = pixellight::shadows(px);
    return (reflectedUnder(px, s, occlusion(ao, px.P), cubeSampler) + throughLights(px, s, t)) +
           (emission * scene::emissionScale() + pixellight::ambient(px)) * ao;
}
} // namespace diablo4::actorlight
