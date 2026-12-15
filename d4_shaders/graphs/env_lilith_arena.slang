// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_vertAnim_vat_rigid_body_dynamic_lilith_arena`: the
// rigid-body props' world-dyed surface, tinted by the vertex colour, with a
// glowing edge the vertex animation's TEXCOORD14 places; the second vertex
// colour fades it out.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The UV sets after the rigid body's six interpolants.
public struct PropSetsAt11 : IPropSets
{
    static float4 set0(D4Interpolants i) { return i.texcoord11(); }
    static float4 set1(D4Interpolants i) { return i.texcoord12(); }
    static float4 set2(D4Interpolants i) { return i.texcoord13(); }
}

public struct EnvPropLilithArena : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float threshold = d4DitherThreshold(i.position().xy);
        D4Surface s = d4DyedSurface<PropSetsAt11>(i, threshold);
        float3 tinted = mat(ColorTint).xyz * s.albedo;
        float3 color = lerp(s.albedo, tinted, mat(ColorTintIntensity));

        float4 edge = i.texcoord14();
        float band = clamp(max((1.0 - edge.x + edge.y) * 3.0, (5.0 - edge.x + edge.y) * 0.200000003), 0.0, 1.0);
        float rim = pow(1.0 - band, mat(EdgeGlowMultiplier)) * i.color0().x * mat(EmissiveMultiplier);

        s.albedo = lerp(color, tinted, i.color0().x);
        s.emission = max(d4PropGlow(PropSetsAt11.set2(i).xy, threshold), rim);
        s.coverage = i.color1().x >= threshold ? 1.0 : 0.0;
        return s;
    }
};
