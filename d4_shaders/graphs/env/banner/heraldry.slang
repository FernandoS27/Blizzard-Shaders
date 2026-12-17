// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_heraldry` and `scene_def_gbuff_heraldry`: a banner's heraldry.
// Three base colours by a mask's channels, the embroidery and trim colours over
// them, and five icon layers (HeraldryLayout' TEXCOORD13-15) in the icon colour,
// all shaded by the albedo map's grey.

#include "prelude.slangh"

/// The heraldry's sets: the shade on TEXCOORD7.zw, the normal on 8.zw, the alpha on
/// 9.xy, the embroidery on 10.xy, the trim and the base's mask on 11, the roughness on
/// 12.zw, the five icon layers on 13, 14 and 15.xy.
public struct HeraldryLayout
{
    public float2 shade, normal, alpha, embroidery, trim, baseMask, roughness;
    public float2 icon1, icon2, icon3, icon4, icon5;

    public __init(Interpolants i)
    {
        shade = i.texcoord7().zw;
        normal = i.texcoord8().zw;
        alpha = i.texcoord9().xy;
        embroidery = i.texcoord10().xy;
        split(i.texcoord11(), trim, baseMask);
        roughness = i.texcoord12().zw;
        split(i.texcoord13(), icon1, icon2);
        split(i.texcoord14(), icon3, icon4);
        icon5 = i.texcoord15().xy;
    }
};

public struct EnvHeraldry : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        HeraldryLayout uv = HeraldryLayout(i);
        float4 m = sampleMap(env::heraldryBaseMaskMap, uv.baseMask);
        float3 base = mat(HeraldryBaseColor01).xyz * m.x + mat(HeraldryBaseColor02).xyz * m.y +
                      mat(HeraldryBaseColor03).xyz * m.z;
        float bias = scene::mipBias() - 1.0;
        float icons = env::heraldryIconMap1.SampleBias(heraldrySampler, uv.icon1, bias).x +
                      env::heraldryIconMap2.SampleBias(heraldrySampler, uv.icon2, bias).x +
                      env::heraldryIconMap3.SampleBias(heraldrySampler, uv.icon3, bias).x +
                      env::heraldryIconMap4.SampleBias(heraldrySampler, uv.icon4, bias).x +
                      env::heraldryIconMap5.SampleBias(heraldrySampler, uv.icon5, bias).x;
        float3 c = lerp(saturate(base), mat(HeraldryEmbroideryColor01).xyz, sampleMap(env::embroideryMap, uv.embroidery).x);
        c = lerp(c, mat(HeraldryTrimColor01).xyz, sampleMap(worldDyeMask, uv.trim).x);
        float shade = sampleMap(albedo, uv.shade).x;
        float k = saturate(icons);

        Surface s;
        s.albedo = lerp(c, mat(HeraldryIconColor01).xyz, k) * lerp(shade, 1.0, k * 0.5);
        s.roughness = sampleMap(roughness, uv.roughness).x;
        s.metal = 0.0;
        s.ao = 1.0;
        s.normal = unpackNormal(sampleMap(normal, uv.normal).xy);
        s.emission = 0.0;
        s.coverage = 1.0;
        s.alpha = sampleMap(env::heraldryAlphaMap, uv.alpha).x;
        return s;
    }
};
