// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The backdrop skies (V5 round 5, fork K2) under roots/sky/sky_ps.slang: one flat colour from
// the material, no map. Their vertex program writes no view position, so the root's velocity is
// the view origin's.

#include "prelude.slangh"

/// `IconMatteSkybox`, the UI icons' backdrop: the material's colour and alpha.
public struct SkyMatte : ISkyGraph
{
    public static float4 evaluate(Interpolants i) { return mat(Color); }
};

/// `sky_goldenimage_color`: the material's colour, and it by Emissive as glow by the effects'
/// emission scale, opaque.
public struct SkyGoldenImage : ISkyGlowGraph
{
    public static float4 evaluate(Interpolants i, out float3 glow)
    {
        float3 c = mat(Color).xyz;
        glow = (c * mat(Emissive)) * scene::emissionScale();
        return float4(glow + c, 1.0);
    }
};
