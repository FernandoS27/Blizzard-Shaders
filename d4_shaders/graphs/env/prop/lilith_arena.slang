// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_vertAnim_vat_rigid_body_dynamic_lilith_arena`: the
// rigid-body props' world-dyed surface, tinted by the vertex colour, with a
// glowing edge the vertex animation's TEXCOORD14 places; the second vertex
// colour fades it out.

#include "prelude.slangh"

/// The sets after the rigid body's six interpolants, and the edge it places.
struct LilithArenaLayout
{
    env::Uvs maps;
    float4 edge;

    __init(Interpolants i)
    {
        maps = PropLayoutAt11.uvs(i);
        edge = i.texcoord14();
    }
}

public struct EnvPropLilithArena : IGraph
{
    /// The edge's two ramps: a steep one, and a shallow one reaching further.
    static const float kSteepRamp = 3.0;
    static const float kShallowReach = 5.0, kShallowRamp = 0.2;

    public static Surface evaluate(Interpolants i)
    {
        LilithArenaLayout uv = LilithArenaLayout(i);
        float threshold = ditherThreshold(i.position().xy);
        Surface s = env::standardSurface(uv.maps, i, threshold);
        float3 tinted = mat(ColorTint).xyz * s.albedo;
        float3 color = lerp(s.albedo, tinted, mat(ColorTintIntensity));

        float4 edge = uv.edge;
        float band = clamp(max((1.0 - edge.x + edge.y) * kSteepRamp, (kShallowReach - edge.x + edge.y) * kShallowRamp), 0.0, 1.0);
        float rim = pow(1.0 - band, mat(EdgeGlowMultiplier)) * i.color0().x * mat(EmissiveMultiplier);

        s.albedo = lerp(color, tinted, i.color0().x);
        s.emission = max(env::propGlow(uv.maps.emissive, threshold), rim);
        s.coverage = i.color1().x >= threshold ? 1.0 : 0.0;
        return s;
    }
};
