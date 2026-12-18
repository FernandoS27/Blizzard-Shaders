// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The missing material, `magenta` (V5 round 5, fork T2): graphs/vfx/actor_transparent.slang's
// VfxLitFrontMagenta, glowing, lit under the dimming lights as the folded fully rough
// dielectrics are (graphs/vfx/actor_transparent_folded.slang), its green apart
// (nodes/vfx/pixel_lighting_magenta.slang). Root: roots/vfx/forward_velocity_ps.slang.

#include "prelude.slangh"
__include "graphs/vfx/actor_transparent_folded";

/// VfxLitDimmedRough glowing, its green lit by its specular alone (magentalight::shadeDimmed).
public struct VfxLitDimmedMagenta : IVfxLitLight
{
    public static float3 shade(VfxLitSurface s, float3 P, float3 N)
    {
        pixellight::Pixel px = pixellight::pixel(P, N, normalize(-P), s.albedo, s.metal, s.roughness);
        return magentalight::shadeDimmed(px, s.albedo, s.emission, passSampler3, vfxLitFalloffEpsilon());
    }
};
