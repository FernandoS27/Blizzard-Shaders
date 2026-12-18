// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `IGC_vfx_actor_transparent_paint_vertexAnim_lit` (V5 round 5, fork T1): the cinematics' paint,
// the simulation's surface drawn forward (graphs/vfx/actor.slang's VfxActorSimulation, its
// Helltide water as `vfx_actor_blend_simulation_lit_pbr`'s): no maps, two colours lerped by the
// vertex fresnel on the vertex's view normal; lit per pixel with the probes' light through it
// as through glass, by Translucency (nodes/vfx/pixel_lighting_refracted.slang); then the fog
// volumes; its alpha 1. Its root is roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor";

/// The paint: VfxActorSimulation's colour, its glow the emissive value by the vertex fresnel's
/// (plus Fresnel Add Emissive) or, with no fresnel, whole unless the blend adds.
public struct VfxActorPaint : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float4 vertexFresnel = VfxSimulationLayout.fresnel(i);
        float scale = matOn(FresnelToggle) ? vertexFresnel.x : 1.0;
        float3 color = (mat(Color2).xyz - mat(Color).xyz) * scale + mat(Color).xyz;
        color = (matOn(FakeReflectionUsesAlphaAsMask) ? i.color1().x : 1.0) * color;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        float plain = mat(FresnelEmissiveBlendMode) == FresnelBlend.Add ? 0.0 : 1.0;
        float fresnel = mat(ZSwitchActorFresnelEmissiveMethod) == FresnelMethod.None ? plain
                                                                                     : mat(FresnelAddEmissive) + vertexFresnel.y;
        float glowExposed = ((mat(Emissive) * actor::vfxValues().x) * mat(EmissiveMultiplier)) * fresnel;
        float emission = (matOn(ExposureCompensationEnabled) ? glowExposed / viewExposure() : glowExposed) *
                         mat(RemotePlayerAlphaFadeValue);
        float3 albedo = saturate(vfxWaterAlbedo(vfxHostileTint(recolored)));

        float3 P = i.viewPosition();
        pixellight::Pixel px = pixellight::pixel(P, normalize(i.viewNormal()), normalize(-P), albedo, saturate(mat(Metalness)),
                                                 saturate(vfxWaterRoughness(mat(Roughness))));
        float3 lit = refractlight::shade(px, albedo * emission, saturate(mat(Translucency)), passSampler3);
        // The fog volumes' far depth shares the exposure's sampler.
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                             exposureSampler),
                      1.0);
    }
};
