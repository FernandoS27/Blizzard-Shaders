// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The uber particle's colour as its forward graphs take it (V5 round 2, fork U): where the
// colour map is read, and the tint and recolour over it. The UVs and the dye's point come from
// the graph's policies (graphs/vfx/particle.slang).

#include "prelude.slangh"

namespace diablo4::vfx
{
/// Where the colour map is read: along its gradient at @p gradientU across and @p gradientV up,
/// kept off its edge texels, where Color Method is Gradient; else at @p mapUv.
public float2 uberColorUv(float gradientU, float gradientV, float2 mapUv)
{
    return mat(ZSwitchParticleColorMethod) == ColorMethod.Gradient ? vfxGradientClamp(float2(gradientU, 1.0 - gradientV)) : mapUv;
}

/// The colour @p color under the global tint and the vertex's colour, recoloured along the dye's
/// point @p dyeT and tinted for a hostile player's effect.
public float3 uberFinish(Interpolants i, float3 color, float dyeT)
{
    return vfxHostileTint(uberRecolor((mat(ColorGlobalTint).xyz * i.color0().xyz) * color, dyeT));
}
} // namespace diablo4::vfx
