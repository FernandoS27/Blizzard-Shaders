// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `Remesh`: the distant stand-in baked from a level's props.

implementing d4_shaders;
using namespace diablo4;

/// An albedo and a full tangent-space normal (id 11, all three channels), the
/// albedo darkened by the weather. No material values: rough, bare and lit.
public struct EnvRemesh : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord7().xy;
        float4 base = sampleMap(albedo, uv);

        Surface s;
        s.albedo = base.rgb * -0.100000024 * scene::wetness().y + base.rgb;
        s.roughness = 1.0;
        s.metal = 0.0;
        s.ao = 1.0;
        s.normal = sampleMap(tex11, uv).xyz * 2.0 - 1.0;
        s.emission = 0.0;
        s.coverage = 1.0;
        s.alpha = base.a;
        return s;
    }
};
