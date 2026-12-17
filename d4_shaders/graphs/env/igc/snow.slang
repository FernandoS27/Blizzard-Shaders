// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `igc_snow_def_gbuff_basic_subsurface`: snow on EnvIgcCharacter's detail maps, each under
// a mask map of its own, lit through everywhere in one colour.

#include "prelude.slangh"
__include "graphs/env/igc/blood_tears";
__include "graphs/env/igc/igc";

/// The albedo brightened, bare metal, the detail normal untilted.
public struct EnvIgcSnow : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        IgcUvs uv = IgcUvs.snow(i);
        float3 m = float3(sampleMap(env::snowMaskMap1, uv.mask1).x, sampleMap(env::snowMaskMap2, uv.mask2).x,
                          sampleMap(env::snowMaskMap3, uv.mask3).x);
        IgcDetail detail = igcDetailRs1FirstWith(i, m, uv.detail1, uv.detail2, uv.detail3, uv.normal, uv.roughness);

        actor::Surface s;
        s.albedo = mat(IGCSnowBrightness) * sampleMap(albedo, uv.albedo).rgb;
        s.roughness = env::igcContrast(detail.rough);
        s.metal = 0.0;
        s.ao = sampleMap(ao, uv.ao).x;
        s.viewNormal = tangentToView(detail.normal, i);
        s.emission = 0.0;
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};

public struct IgcSnowTranslucency : IActorTranslucency
{
    public static float3 color(Interpolants i)
    {
        return mat(IGCSnowTranslucencyColor).xyz * saturate(max(mat(TranslucencyIntensity),
                                                                mat(TranslucencyMinimumBrightness)));
    }
};
