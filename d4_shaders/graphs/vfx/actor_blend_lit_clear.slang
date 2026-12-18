// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Fork A's lit uber (graphs/vfx/actor_blend_lit.slang) with no shadow map and no cloud shadow
// (V5 round 3, fork G): `vfx_actor_transparent_lit_noShadows_environment`, lit by
// pixellight::shadeClear (nodes/vfx/pixel_lighting_clear.slang). Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_blend_lit";

/// The plain form lit with no shadow map and no cloud shadow, its lights' falloffs always soft.
public struct VfxBlendLitClear : IVfxBlendLitForm
{
    public override static float3 shade(pixellight::Pixel px, float3 emission)
    {
        return pixellight::shadeClear(px, emission, vfxNoiseSampler, vertexlight::kSoftFalloffEpsilon);
    }
};
