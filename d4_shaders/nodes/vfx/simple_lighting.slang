// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The forward uber's simple light, per pixel (`vfx_actor_blend_uber_lit_simpleLighting` and its
// forms; V5 round 3, fork B): the frame's lights as the forward pass lays them in CBLights
// (frame::forwardLightCounts), each shadowed by one compare of its map at the pixel as the lit
// particles' nine are (nodes/vfx/forward_lighting.slang), diffuse only, with the spots' projected
// textures and the probe's SH ambient of the per-pixel light (nodes/vfx/pixel_lighting.slang).
// Points and directions are in view space.

#include "prelude.slangh"

namespace diablo4::simplelight
{
/// What of the SH ambient a pixel with no metal keeps: its diffuse over pi less the dielectric's
/// specular.
static const float kDielectricAmbient = 0.30557746; // formula: float(1 / pi) * 0.96

/// The shadows at view point @p P, one compare each, 1 for each light there is not.
pixellight::Shadows shadows(float3 P)
{
    float4 world = float4(vertex::applyRow(scene::inverseViewRow(0), P), vertex::applyRow(scene::inverseViewRow(1), P),
                          vertex::applyRow(scene::inverseViewRow(2), P), vertex::applyRow(scene::inverseViewRow(3), P));
    float4 view = float4(P, 1.0);
    frame::ForwardLightCounts count = frame::forwardLightCounts();

    float sun = 1.0;
    if (count.sun != 0)
    {
        float depth = -P.z;
        sun = vertexlight::cascade(pass66, 0, world, depth) + vertexlight::cascade(pass67, 1, world, depth) +
              (1.0 - vertexlight::cascadeOut(2, depth)) * vertexlight::cascadeIn(2, depth);
    }
    pixellight::Shadows s;
    s.directional[0] = count.shadowedDirectional > 0 ? vertexlight::directionalShadow(pass153, 0, world) : 1.0;
    s.directional[1] = count.shadowedDirectional > 1 ? vertexlight::directionalShadow(pass249, 1, world) : 1.0;
    s.point[0] = count.shadowedPoint > 0 ? vertexlight::pointShadow(pass73, 0, view) : 1.0;
    s.point[1] = count.shadowedPoint > 1 ? vertexlight::pointShadow(pass74, 1, view) : 1.0;
    s.point[2] = count.shadowedPoint > 2 ? vertexlight::pointShadow(pass75, 2, view) : 1.0;
    s.point[3] = count.shadowedPoint > 3 ? vertexlight::pointShadow(pass76, 3, view) : 1.0;
    s.spot[0] = count.shadowedSpot > 0 ? vertexlight::spotShadow(pass69, 0, view) : 1.0;
    s.spot[1] = count.shadowedSpot > 1 ? vertexlight::spotShadow(pass70, 1, view) : 1.0;
    s.spot[2] = count.shadowedSpot > 2 ? vertexlight::spotShadow(pass71, 2, view) : 1.0;
    s.spot[3] = count.shadowedSpot > 3 ? vertexlight::spotShadow(pass72, 3, view) : 1.0;
    s.sun = scene::sunShadowFloor() * (1.0 - sun) + sun;
    s.cookie[0] = pixellight::hasCookie(0, count.shadowedSpot) ? pixellight::cookie(pass136, 0, world) : 1.0;
    s.cookie[1] = pixellight::hasCookie(1, count.shadowedSpot) ? pixellight::cookie(pass137, 1, world) : 1.0;
    s.cookie[2] = pixellight::hasCookie(2, count.shadowedSpot) ? pixellight::cookie(pass138, 2, world) : 1.0;
    s.cookie[3] = pixellight::hasCookie(3, count.shadowedSpot) ? pixellight::cookie(pass139, 3, world) : 1.0;
    return s;
}

/// The lights' diffuse over pi at view point @p P on unit normal @p N, before the frame's scale.
float3 diffuse(float3 P, float3 N, pixellight::Shadows s)
{
    frame::ForwardLightCounts count = frame::forwardLightCounts();
    float epsilon = actor::effectSoftFalloff() > 0.0 ? vertexlight::kSoftFalloffEpsilon : vertexlight::kFalloffEpsilon;
    const int sunRow = frame::kForwardSunRow;

    float3 front = 0.0;
    if (count.sun != 0)
        front = saturate(dot(N, -frame::directionalLightDirection(sunRow))) * kInvPi * s.sun *
                frame::directionalLightColor(sunRow).xyz;
    for (int i = 0; i < count.directional && i < 32; i++)
    {
        int row = frame::forwardDirectionalRow(i);
        front = saturate(dot(N, -frame::directionalLightDirection(row))) * kInvPi * vertexlight::lightRegion(row, P) *
                    frame::directionalLightColor(row).xyz + front;
    }
    for (int i = 0; i < count.shadowedDirectional && i < 2; i++)
    {
        int row = frame::forwardShadowedDirectionalRow(i);
        front = saturate(dot(N, -frame::directionalLightDirection(row))) * kInvPi * vertexlight::lightRegion(row, P) *
                    frame::directionalLightColor(row).xyz * s.directional[i] + front;
    }
    for (int i = 0; i < count.point && i < 32; i++)
    {
        int row = frame::forwardPointRow(i);
        vertexlight::LocalLight l = vertexlight::pointLight(row, P, epsilon);
        front = saturate(dot(N, l.L)) * kInvPi * l.falloff * frame::pointLightColor(row).xyz + front;
    }
    for (int i = 0; i < count.shadowedPoint && i < 4; i++)
    {
        int row = frame::forwardShadowedPointRow(i);
        vertexlight::LocalLight l = vertexlight::pointLight(row, P, epsilon);
        front = saturate(dot(N, l.L)) * kInvPi * l.falloff * frame::pointLightColor(row).xyz * s.point[i] + front;
    }
    for (int i = 0; i < count.spot && i < 32; i++)
    {
        int row = frame::forwardSpotRow(i);
        vertexlight::LocalLight l = vertexlight::spotLight(row, P, epsilon);
        front = frame::spotLightColor(row).xyz * (saturate(dot(N, l.L)) * kInvPi) * l.falloff + front;
    }
    for (int i = 0; i < count.shadowedSpot && i < 4; i++)
    {
        int row = frame::forwardShadowedSpotRow(i);
        vertexlight::LocalLight l = vertexlight::spotLight(row, P, epsilon);
        front = frame::spotLightColor(row).xyz * (saturate(dot(N, l.L)) * kInvPi) * l.falloff * s.spot[i] * s.cookie[i] +
                front;
    }
    if (count.capsule != 0)
    {
        vertexlight::LocalLight l = vertexlight::capsuleLight(698, P, epsilon);
        front = saturate(dot(N, l.L)) * kInvPi * l.falloff * frame::capsuleLightColor().xyz + front;
    }
    return front;
}

/// The pixel at view point @p P, unit normal @p N, of @p albedo and @p metal, lit: its
/// @p emission and the lights' diffuse on the albedo, over the SH ambient; before the fog. Where
/// @p filtered, its shadows are the per-pixel light's, filtered about it.
public float3 shade(float3 P, float3 N, float3 albedo, float metal, float emission, bool filtered = false)
{
    pixellight::Pixel px = pixellight::pixel(P, N, normalize(-P), albedo, metal, 1.0);
    pixellight::Shadows s;
    if (filtered)
        s = pixellight::shadows(px);
    else
        s = shadows(P);
    float3 front = diffuse(P, N, s);
    return (scene::emissionScale() * emission + scene::diffuseScale() * front) * albedo + pixellight::ambient(px);
}

/// As shade, of a pixel with no metal: the SH ambient joins the lights on the albedo.
public float3 shadeDielectric(float3 P, float3 N, float3 albedo, float emission)
{
    float3 front = diffuse(P, N, shadows(P));
    float3 ambient = vertexlight::shAmbient(N) * kDielectricAmbient * scene::diffuseScale() * scene::ambientScale();
    return ((ambient + scene::diffuseScale() * front) + scene::emissionScale() * emission) * albedo;
}
} // namespace diablo4::simplelight
