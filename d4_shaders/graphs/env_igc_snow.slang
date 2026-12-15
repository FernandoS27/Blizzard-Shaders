// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `igc_snow_def_gbuff_basic_subsurface`: snow on EnvIgcCharacter's detail maps, each under
// a mask map of its own, lit through everywhere in one colour.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The albedo brightened, bare metal, the detail normal untilted.
public struct EnvIgcSnow : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float4 uv7 = i.texcoord7(), uv8 = i.texcoord8(), uv9 = i.texcoord9(), uv10 = i.texcoord10(),
               uv11 = i.texcoord11();
        float3 m = float3(d4Sample(tex97, uv7.zw).x, d4Sample(tex98, uv8.zw).x, d4Sample(tex99, uv9.zw).x);
        IgcDetail detail = igcDetailRs1FirstWith(i, m, uv10.xy, uv10.zw, uv11.xy, uv9.xy, uv11.zw);

        D4ActorSurface s;
        s.albedo = mat(IGCSnowBrightness) * d4Sample(albedo, uv7.xy).rgb;
        s.roughness = d4IgcContrast(detail.rough);
        s.metal = 0.0;
        s.ao = d4Sample(ao, uv8.xy).x;
        s.viewNormal = d4TangentToView(detail.normal, i);
        s.emission = 0.0;
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};

public struct IgcSnowTranslucency : IActorTranslucency
{
    public static float3 color(D4Interpolants i)
    {
        return mat(IGCSnowTranslucencyColor).xyz * saturate(max(mat(TranslucencyIntensity),
                                                                mat(TranslucencyMinimumBrightness)));
    }
    public static bool on(D4Interpolants i) { return true; }
};
