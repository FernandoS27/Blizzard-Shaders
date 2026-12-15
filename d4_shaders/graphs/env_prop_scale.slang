// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_opaque_scale_vertAnim`: bare maps, no material values; the alpha map
// (tex108, through a sampler of its own) is what the test cuts.

implementing d4_shaders;

#ifndef D4_S_scaleAlphaSampler
#define D4_S_scaleAlphaSampler s0
#endif
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_scaleAlphaSampler, 2)]]
#endif
SamplerState scaleAlphaSampler : register(D4_S_scaleAlphaSampler);

public struct EnvPropScaleVertAnim : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv7 = i.texcoord7(), uv8 = i.texcoord8();

        D4Surface s;
        s.albedo = d4Sample(albedo, uv7.xy).rgb;
        s.roughness = d4Sample(roughness, uv8.zw).x;
        s.metal = 0.0;
        s.ao = 1.0;
        s.normal = d4UnpackNormal(d4Sample(normal, uv7.zw).xy);
        s.emission = 0.0;
        s.coverage = 1.0;
        s.alpha = d4SampleWith(tex108, scaleAlphaSampler, uv8.xy).x;
        return s;
    }
};
