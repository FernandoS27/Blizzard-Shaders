// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The inferno's and the zeal afterimage's vertex half (graphs/vfx/actor_inferno.slang):
// VfxActorIndexedUvs's pairs, and the fresnel the pixel half lerps toward.

#include "prelude.slangh"

/// The fresnel by Fresnel Inverse Power and Fresnel Slope, inverted by Fresnel Inverse.
public struct VfxFresnelInversePower : IVfxVertexFresnel
{
    public static float4 value(float facing)
    {
        return float4(vfxFresnelTerm(log2(facing), mat(FresnelInversePower), mat(FresnelSlope), mat(FresnelInverse)), 0.0,
                      0.0, 0.0);
    }
};
