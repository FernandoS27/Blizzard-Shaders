// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' soft colour noise (`mount_gsoft_colorNoise_emissive`, layer 22): MountColorNoise's
// surface, laid over the G-buffer by its albedo's alpha (roots/blend/actor_blend_ps.slang).

#include "prelude.slangh"
__include "graphs/actor/mount/color_noise";

/// The colour noise's albedo alpha: MountColorNoise hands its policy none.
public struct MountOpacityColorNoiseAlbedo : IMountOpacity
{
    public static float alpha(float albedoAlpha, Interpolants i)
    {
        return sampleMap(albedo, MountColorNoiseUvs(i).albedo).w;
    }
};
