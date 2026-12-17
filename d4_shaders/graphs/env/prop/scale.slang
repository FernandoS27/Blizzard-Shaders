// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_opaque_scale_vertAnim`: bare maps, no material values; the alpha map
// (through a sampler of its own) is what the test cuts.

#include "prelude.slangh"

/// The albedo and normal, the alpha and roughness.
struct ScaleUvs
{
    float2 albedo, normal, alpha, roughness;

    __init(Interpolants i)
    {
        split(i.texcoord7(), albedo, normal);
        split(i.texcoord8(), alpha, roughness);
    }
}

public struct EnvPropScaleVertAnim : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        ScaleUvs uv = ScaleUvs(i);

        Surface s;
        s.albedo = sampleMap(albedo, uv.albedo).rgb;
        s.roughness = sampleMap(roughness, uv.roughness).x;
        s.metal = 0.0;
        s.ao = 1.0;
        s.normal = unpackNormal(sampleMap(normal, uv.normal).xy);
        s.emission = 0.0;
        s.coverage = 1.0;
        s.alpha = sampleMapWith(env::alphaMap, scaleAlphaSampler, uv.alpha).x;
        return s;
    }
};
