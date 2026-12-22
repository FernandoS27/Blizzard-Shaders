// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The simple light through a translucent surface (V5 round 3, fork G: the `_translucent` and
// `_lit_noiseAdditive` effect actors, the lit flipbooks and footage planes): simplelight's
// diffuse on the albedo (nodes/vfx/simple_lighting.slang), and with it the light through the
// surface from behind (pixellight::throughLights) and the SH ambient; their shadows with the
// per-pixel light's cube bias.

#include "prelude.slangh"

namespace diablo4::simplelight
{
/// vertexlight::pointShadow's one compare, with the per-pixel light's smaller depth bias.
float pointShadowFine(TextureCube<float4> cube, int k, float4 view)
{
    float3 q = mul(frame::pointShadowFrame(k), view);
    float3 a = abs(q);
    float major = a.x > a.y && a.x > a.z ? a.x : (a.y > a.z ? a.y : a.z);
    float4 depth = frame::pointShadowDepth(k);
    float lit = cube.SampleCmpLevelZero(passShadowSampler, normalize(q),
                                        (major * depth.y - depth.x) / major - pixellight::kCubeTapBias);
    int row = frame::forwardShadowedPointRow(k);
    return vertexlight::shadowLeft(lit, frame::pointLightShadowKeep(row), length(q), frame::pointLightShadowFade(row));
}

/// shadows with the point cubes' depth bias of the per-pixel light (the `_translucent`, flipbook
/// lit, fog and footage actors).
pixellight::Shadows shadowsFine(float3 P)
{
    pixellight::Shadows s = shadows(P);
    float4 view = float4(P, 1.0);
    frame::ForwardLightCounts count = frame::forwardLightCounts();
    s.point[0] = count.shadowedPoint > 0 ? pointShadowFine(pass73, 0, view) : 1.0;
    s.point[1] = count.shadowedPoint > 1 ? pointShadowFine(pass74, 1, view) : 1.0;
    s.point[2] = count.shadowedPoint > 2 ? pointShadowFine(pass75, 2, view) : 1.0;
    s.point[3] = count.shadowedPoint > 3 ? pointShadowFine(pass76, 3, view) : 1.0;
    return s;
}

/// shade under shadowsFine (the footage planes' uber).
float3 shadeFine(float3 P, float3 N, float3 albedo, float metal, float emission)
{
    pixellight::Pixel px = pixellight::pixel(P, N, normalize(-P), albedo, metal, 1.0);
    float3 front = diffuse(P, N, shadowsFine(P));
    return (scene::emissionScale() * emission + scene::diffuseScale() * front) * albedo + pixellight::ambient(px);
}

/// diffuse with the local lights' falloff kept finite by @p epsilon: the programs without the
/// actor's constants (the `_noShadows` forms) take vertexlight::kSoftFalloffEpsilon.
float3 diffuseWith(float3 P, float3 N, pixellight::Shadows s, float epsilon)
{
    frame::ForwardLightCounts count = frame::forwardLightCounts();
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

/// The pixel at view point @p P, unit normal @p N, of @p albedo and @p metal, lit under shadows
/// @p s, its local lights' falloff kept finite by @p epsilon: the light through it tinted by
/// @p translucency and the SH ambient, then its @p emission and the lights' diffuse on the
/// albedo; before the fog.
float3 shadeTranslucent(float3 P, float3 N, float3 albedo, float metal, float emission, float3 translucency,
                        pixellight::Shadows s, float epsilon)
{
    pixellight::Pixel px = pixellight::pixel(P, N, normalize(-P), albedo, metal, 1.0);
    float3 front = diffuseWith(P, N, s, epsilon);
    return (pixellight::throughLights(px, s, translucency) + pixellight::ambient(px)) +
           (scene::emissionScale() * emission + scene::diffuseScale() * front) * albedo;
}

/// diffuseWith with each light weighed by what the dimming lights leave, @p left
/// (vertexlight::dimming).
float3 diffuseDimmed(float3 P, float3 N, pixellight::Shadows s, float epsilon, float left)
{
    frame::ForwardLightCounts count = frame::forwardLightCounts();
    const int sunRow = frame::kForwardSunRow;

    float3 front = 0.0;
    if (count.sun != 0)
        front = saturate(dot(N, -frame::directionalLightDirection(sunRow))) * kInvPi * (left * s.sun) *
                frame::directionalLightColor(sunRow).xyz;
    for (int i = 0; i < count.directional && i < 32; i++)
    {
        int row = frame::forwardDirectionalRow(i);
        front = saturate(dot(N, -frame::directionalLightDirection(row))) * kInvPi * (vertexlight::lightRegion(row, P) * left) *
                    frame::directionalLightColor(row).xyz + front;
    }
    for (int i = 0; i < count.shadowedDirectional && i < 2; i++)
    {
        int row = frame::forwardShadowedDirectionalRow(i);
        front = saturate(dot(N, -frame::directionalLightDirection(row))) * kInvPi * (vertexlight::lightRegion(row, P) * left) *
                    frame::directionalLightColor(row).xyz * s.directional[i] + front;
    }
    for (int i = 0; i < count.point && i < 32; i++)
    {
        int row = frame::forwardPointRow(i);
        vertexlight::LocalLight l = vertexlight::pointLight(row, P, epsilon);
        front = saturate(dot(N, l.L)) * kInvPi * (l.falloff * left) * frame::pointLightColor(row).xyz + front;
    }
    for (int i = 0; i < count.shadowedPoint && i < 4; i++)
    {
        int row = frame::forwardShadowedPointRow(i);
        vertexlight::LocalLight l = vertexlight::pointLight(row, P, epsilon);
        front = saturate(dot(N, l.L)) * kInvPi * (l.falloff * left) * frame::pointLightColor(row).xyz * s.point[i] + front;
    }
    for (int i = 0; i < count.spot && i < 32; i++)
    {
        int row = frame::forwardSpotRow(i);
        vertexlight::LocalLight l = vertexlight::spotLight(row, P, epsilon);
        front = frame::spotLightColor(row).xyz * (saturate(dot(N, l.L)) * kInvPi * left) * l.falloff + front;
    }
    for (int i = 0; i < count.shadowedSpot && i < 4; i++)
    {
        int row = frame::forwardShadowedSpotRow(i);
        vertexlight::LocalLight l = vertexlight::spotLight(row, P, epsilon);
        front = frame::spotLightColor(row).xyz * (saturate(dot(N, l.L)) * kInvPi * left) * l.falloff * s.spot[i] *
                    s.cookie[i] + front;
    }
    if (count.capsule != 0)
    {
        vertexlight::LocalLight l = vertexlight::capsuleLight(698, P, epsilon);
        front = saturate(dot(N, l.L)) * kInvPi * (l.falloff * left) * frame::capsuleLightColor().xyz + front;
    }
    return front;
}

/// The light on a white dielectric, its lights dimmed (diffuseDimmed), under shadows @p s and the
/// actor's falloff.
float3 lightDimmed(float3 P, float3 N, pixellight::Shadows s)
{
    float epsilon = actor::effectSoftFalloff() > 0.0 ? vertexlight::kSoftFalloffEpsilon : vertexlight::kFalloffEpsilon;
    float3 front = diffuseDimmed(P, N, s, epsilon, vertexlight::dimming(P));
    float3 ambient = vertexlight::shAmbient(N) * kDielectricAmbient * scene::diffuseScale() * scene::ambientScale();
    return ambient + scene::diffuseScale() * front;
}

/// shadeDielectric without emission, under lightDimmed's light.
float3 shadeDimmed(float3 P, float3 N, float3 albedo, pixellight::Shadows s) { return lightDimmed(P, N, s) * albedo; }

/// shadeDimmed with the pixel's @p emission on its albedo: the ghosts' light.
float3 shadeDimmedGlowing(float3 P, float3 N, float3 albedo, float3 emission, pixellight::Shadows s)
{
    return (lightDimmed(P, N, s) + scene::emissionScale() * emission) * albedo;
}

/// As shadeTranslucent, of a pixel with no metal (shadeDielectric's light) whose local lights are
/// always soft: the light through it joins after the albedo.
float3 shadeTranslucentDielectric(float3 P, float3 N, float3 albedo, float emission, float3 translucency,
                                  pixellight::Shadows s)
{
    pixellight::Pixel px = pixellight::pixel(P, N, normalize(-P), albedo, 0.0, 1.0);
    float3 front = diffuseWith(P, N, s, vertexlight::kSoftFalloffEpsilon);
    float3 ambient = vertexlight::shAmbient(N) * kDielectricAmbient * scene::diffuseScale() * scene::ambientScale();
    return ((ambient + scene::diffuseScale() * front) + scene::emissionScale() * emission) * albedo +
           pixellight::throughLights(px, s, translucency);
}
} // namespace diablo4::simplelight
