// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `environmentVFX_actor_transparent_uber_pbr_lit_noShadows` (V5 round 3, fork H): the simply lit
// forward uber (graphs/vfx/actor_blend_simple_lit.slang) under the simple light without its
// shadow maps (nodes/vfx/simple_unshadowed.slang), its local lights' soft falloff always on (no
// actor reads it). Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_blend_simple_lit";

namespace diablo4::vfx
{
/// simplelight::diffuse with the soft falloff's epsilon, whatever the actor's switch says.
float3 simpleDiffuseSoft(float3 P, float3 N, pixellight::Shadows s)
{
    frame::ForwardLightCounts count = frame::forwardLightCounts();
    const float epsilon = vertexlight::kSoftFalloffEpsilon;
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

/// simplelight::shadeUnshadowed over simpleDiffuseSoft.
float3 simpleShadeUnshadowedSoft(float3 P, float3 N, float3 albedo, float metal, float emission)
{
    pixellight::Pixel px = pixellight::pixel(P, N, normalize(-P), albedo, metal, 1.0);
    float3 front = simpleDiffuseSoft(P, N, simplelight::unshadowed());
    return (scene::emissionScale() * emission + scene::diffuseScale() * front) * albedo + pixellight::ambient(px);
}
} // namespace diablo4::vfx

/// VfxSimpleMapped with no shadow maps and the soft falloff: the normal map, the metal @p M's.
public struct VfxSimpleMappedUnshadowed<M : IVfxPbrSource> : IVfxSimpleForm
{
    public static float3 normal<D : IVfxDistortion>(Interpolants i, float2 offset) { return vfxSimpleMappedNormal<D>(i, offset); }
    public static float3 shade(Interpolants i, float3 N, float3 albedo, float emission)
    {
        return vfx::simpleShadeUnshadowedSoft(i.viewPosition(), N, albedo, saturate(M.metal(i)), emission);
    }
};
