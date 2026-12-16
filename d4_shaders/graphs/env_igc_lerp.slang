// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `IGC_opaque_subsurface_pbr_C_N_R_lerp`: the IGC surface whose colour,
// normal and roughness lerp by IGC Color Lerp from a second set (tex13, tex48,
// tex113) to the first; no glow, no roughness contrast, and a translucency
// strength the blue noise leaves alone.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvIgcLerped : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float k = mat(IGCColorLerp);
        float4 base = sampleMap(albedo, i.texcoord9().xy);
        float3 second = unpackNormal(sampleMap(tex48, i.texcoord8().zw).xy);

        Surface s;
        s.albedo = lerp(sampleMap(tex13, i.texcoord12().zw).rgb, base.rgb, k);
        s.roughness = lerp(sampleMap(tex113, i.texcoord9().zw).x, sampleMap(roughness, i.texcoord7().xy).x, k);
        s.metal = sampleMap(metal, i.texcoord8().xy).x;
        s.ao = sampleMap(ao, i.texcoord10().zw).x;
        s.normal = lerp(second, env::igcNormal(i.texcoord11().xy), k);
        s.emission = 0.0;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = base.a;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        float strength = saturate(max(sampleMap(tex104, i.texcoord11().zw).x * mat(TranslucencyIntensity),
                                      mat(TranslucencyMinimumBrightness)));
        bool on = sampleMap(tex145, i.texcoord10().xy).x > 0.5;
        return env::thinTranslucency(on, sampleMap(tex11, i.texcoord12().xy).rgb * strength);
    }
};
