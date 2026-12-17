// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `igc_actor_gbuff_lit_pbr_2sided`: the IGC actor's maps with the colour as it
// is, its alpha dithered against the blue noise as the actors' hair does.

#include "prelude.slangh"
__include "graphs/env/igc/igc";

public struct EnvIgcActorTwoSided : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        IgcUvs uv = IgcUvs.actor(i);
        float4 base = sampleMap(albedo, uv.albedo);
        // The facing fade's distance is baked to zero: a face seen at all is whole.
        float facing = saturate(abs(dot(normalize(-i.viewPosition()), i.viewNormal())) / 0.0);
        float2 emissiveUv = uv.switchedEmissive();

        Surface s;
        s.albedo = base.rgb;
        s.roughness = env::igcRoughness(uv.roughness);
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = sampleMap(ao, uv.ao).x;
        s.normal = env::igcNormal(uv.normal);
        s.emission = sampleMap(emissiveMaskMap, emissiveUv).x * mat(EmissiveMultiplier);
        s.coverage = 1.0;
        s.alpha = hairDither((base.a * facing) * mat(AlphaBrightnessGlobal), i.position().xy);
        return s;
    }
};
