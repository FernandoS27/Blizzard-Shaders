// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The IGC actors' maps with the colour as it is (no ColorIntensity):
// `igc_actor_gbuff_lit_pbr_emissive` and its two-sided program, whose glow
// IGCEmissiveMultiplier scales, and `igc_bloodswipe_NKU`, whose alpha fades
// along the albedo's V.

#include "prelude.slangh"
__include "graphs/env/igc/igc";


public struct EnvIgcActorEmissive : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        IgcUvs uv = IgcUvs.actorEmissive(i);
        float4 base = sampleMap(albedo, uv.albedo);

        Surface s;
        s.albedo = base.rgb;
        s.roughness = env::igcRoughness(uv.roughness);
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = sampleMap(ao, uv.ao).x;
        s.normal = env::igcNormal(uv.normal);
        s.emission = sampleMap(emissiveMaskMap, uv.switchedEmissive()).x * mat(IGCEmissiveMultiplier);
        s.coverage = 1.0;
        s.alpha = base.a;
        return s;
    }
};

public struct EnvIgcBloodSwipe : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        IgcUvs uv = IgcUvs.actor(i);
        float4 base = sampleMap(albedo, uv.albedo);

        Surface s;
        s.albedo = base.rgb;
        s.roughness = env::igcRoughness(uv.roughness);
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = sampleMap(ao, uv.ao).x;
        s.normal = env::igcNormal(uv.normal);
        s.emission = sampleMap(emissiveMaskMap, uv.switchedEmissive()).x;
        s.coverage = 1.0;
        // The albedo's V, from -1 to 1, fades the swipe along it.
        s.alpha = pow(base.a * pow((uv.albedo.y + 1.0) * 0.5, mat(Alpha1)), mat(Alpha2));
        return s;
    }
};
