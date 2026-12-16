// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_heraldry` and `scene_def_gbuff_heraldry`: a banner's heraldry.
// Three base colours by a mask's channels, the embroidery and trim colours over
// them, and five icon layers (HeraldryUvs' TEXCOORD13-15) in the icon colour,
// all shaded by the albedo map's grey.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

#ifndef D4_S_heraldrySampler
#define D4_S_heraldrySampler s1
#endif
/// The icon layers' sampler.
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_heraldrySampler, 2)]]
#endif
SamplerState heraldrySampler : register(D4_S_heraldrySampler);

public struct EnvHeraldry : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv7 = i.texcoord7(), uv8 = i.texcoord8(), uv11 = i.texcoord11();
        float4 layers01 = i.texcoord13(), layers23 = i.texcoord14();
        float4 m = sampleMap(tex93, uv11.zw);
        float3 base = mat(HeraldryBaseColor01).xyz * m.x + mat(HeraldryBaseColor02).xyz * m.y +
                      mat(HeraldryBaseColor03).xyz * m.z;
        float bias = gStatic[107].w - 1.0;
        float icons = tex16.SampleBias(heraldrySampler, layers01.xy, bias).x +
                      tex14.SampleBias(heraldrySampler, layers01.zw, bias).x +
                      tex12.SampleBias(heraldrySampler, layers23.xy, bias).x +
                      tex19.SampleBias(heraldrySampler, layers23.zw, bias).x +
                      tex42.SampleBias(heraldrySampler, i.texcoord15().xy, bias).x;
        float3 c = lerp(saturate(base), mat(HeraldryEmbroideryColor01).xyz, sampleMap(tex108, i.texcoord10().xy).x);
        c = lerp(c, mat(HeraldryTrimColor01).xyz, sampleMap(worldDyeMask, uv11.xy).x);
        float shade = sampleMap(albedo, uv7.zw).x;
        float k = saturate(icons);

        Surface s;
        s.albedo = lerp(c, mat(HeraldryIconColor01).xyz, k) * lerp(shade, 1.0, k * 0.5);
        s.roughness = sampleMap(roughness, i.texcoord12().zw).x;
        s.metal = 0.0;
        s.ao = 1.0;
        s.normal = unpackNormal(sampleMap(normal, uv8.zw).xy);
        s.emission = 0.0;
        s.coverage = 1.0;
        s.alpha = sampleMap(tex103, i.texcoord9().xy).x;
        return s;
    }
};
