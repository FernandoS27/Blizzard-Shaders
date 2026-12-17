// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `vfx_actor_unique_rogueArrow` (P31): the uber graph's tested form with no shape, noise or
// gradient: its colour map, dissolve and PBR maps, and Helltide's water by the dissolve.

#include "prelude.slangh"

public struct VfxRogueArrow : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_color)).xyz;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorVertex>(color * mat(ColorGlobalTint).xyz);
        float d = vfxDissolve(i, sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_dissolve)).x);
        float glow = vfxGlow(vfxEmissiveMask(i, VfxActorVertex.values(i)), i.texcoord(D4_VFX_FRESNEL).x);
        return vfxDissolvedSurface(i, recolored, d, glow, sampleMap(vfx::roughnessMap, vfxPair(i, D4_VFX_PAIR_roughness)).x,
                                   sampleMap(vfx::metalMap, vfxPair(i, D4_VFX_PAIR_metal)).x,
                                   sampleMapWith(vfx::aoMap, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_ao)).x,
                                   unpackNormal(sampleMap(vfx::normalMap, vfxPair(i, D4_VFX_PAIR_normal)).xy));
    }
};
