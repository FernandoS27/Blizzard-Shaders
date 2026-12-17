// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `IGC_opaque_subsurface_pbr_C_N_R_lerp`: the IGC surface whose colour,
// normal and roughness lerp by IGC Color Lerp from a second set (tex13, tex48,
// tex113) to the first; no glow, no roughness contrast, and a translucency
// strength the blue noise leaves alone.

#include "prelude.slangh"
__include "graphs/env/igc/igc";

public struct EnvIgcLerped : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float k = mat(IGCColorLerp);
        IgcUvs uv = IgcUvs.lerped(i);
        float4 base = sampleMap(albedo, uv.albedo);
        float3 second = unpackNormal(sampleMap(env::layer2NormalMap, uv.secondNormal).xy);

        Surface s;
        s.albedo = lerp(sampleMap(env::layer2AlbedoMap, uv.secondAlbedo).rgb, base.rgb, k);
        s.roughness = lerp(sampleMap(env::layer2RoughnessMap, uv.secondRoughness).x, sampleMap(roughness, uv.roughness).x, k);
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = sampleMap(ao, uv.ao).x;
        s.normal = lerp(second, env::igcNormal(uv.normal), k);
        s.emission = 0.0;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = base.a;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        IgcUvs uv = IgcUvs.lerped(i);
        float strength = saturate(max(sampleMap(env::thicknessMap, uv.thickness).x * mat(TranslucencyIntensity),
                                      mat(TranslucencyMinimumBrightness)));
        bool on = sampleMap(subsurfaceMaskMap, uv.translucencyMask).x > 0.5;
        return env::thinTranslucency(on, sampleMap(env::translucencyColorMap, uv.translucency).rgb * strength);
    }
};
