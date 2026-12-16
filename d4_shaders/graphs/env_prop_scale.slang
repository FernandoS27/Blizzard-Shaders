// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_opaque_scale_vertAnim`: bare maps, no material values; the alpha map
// (tex108, through a sampler of its own) is what the test cuts.

implementing d4_shaders;
using namespace diablo4;

#ifndef D4_S_scaleAlphaSampler
#define D4_S_scaleAlphaSampler s0
#endif
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_scaleAlphaSampler, 2)]]
#endif
SamplerState scaleAlphaSampler : register(D4_S_scaleAlphaSampler);

public struct EnvPropScaleVertAnim : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv7 = i.texcoord7(), uv8 = i.texcoord8();

        Surface s;
        s.albedo = sampleMap(albedo, uv7.xy).rgb;
        s.roughness = sampleMap(roughness, uv8.zw).x;
        s.metal = 0.0;
        s.ao = 1.0;
        s.normal = unpackNormal(sampleMap(normal, uv7.zw).xy);
        s.emission = 0.0;
        s.coverage = 1.0;
        s.alpha = sampleMapWith(tex108, scaleAlphaSampler, uv8.xy).x;
        return s;
    }
};
