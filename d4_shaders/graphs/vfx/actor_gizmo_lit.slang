// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The distance-scaled gizmo (V5 round 3, fork L5): `actor_gizmo_distanceScaling`, opaque, drawn
// forward with its velocity (roots/vfx/forward_velocity_ps.slang). The colour map recoloured as
// the skinned uber's, tinted for a hostile player and wet by Helltide's water; glowing by the
// emissive mask and the vertex's fresnel (vfxGlow); a fully rough dielectric on the mesh's normal
// (VfxLitOpenRough).

#include "prelude.slangh"
__include "graphs/vfx/actor_transparent_folded";

/// The gizmo's surface: opaque, its emission the albedo by the glow over the exposure.
public struct VfxLitFrontGizmo : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        float3 values = VfxActorSkinned.values(i);
        float3 color = sampleMap(vfx::colorMap, vfxPair(i, D4_VFX_PAIR_color)).xyz;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 tinted = vfxHostileTint(vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz));
        float3 albedo = saturate(matOn(RecolorForHelltideWater) ? (scene::helltideWaterColor() - tinted) * vfxWet() + tinted
                                                                : tinted);
        float glowExposed = vfxGlow(vfxEmissiveMask(i, values), i.texcoord(D4_VFX_FRESNEL).x) * mat(EmissiveMultiplier);
        float emission = (matOn(ExposureCompensationEnabled) ? glowExposed / viewExposure() : glowExposed) *
                         mat(RemotePlayerAlphaFadeValue);
        VfxLitSurface s;
        s.albedo = albedo;
        s.normal = i.viewNormal();
        s.roughness = 1.0;
        s.metal = 0.0;
        s.ao = 1.0;
        s.emission = emission * albedo;
        s.alpha = 1.0;
        return s;
    }
};
