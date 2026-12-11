// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `IGC_opaque_subsurface_pbr_C_N_R_lerp`: the IGC surface whose colour,
// normal and roughness lerp by IGC Color Lerp from a second set (tex13, tex48,
// tex113) to the first; no glow, no roughness contrast, and a translucency
// strength the blue noise leaves alone.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvIgcLerped : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float k = mat(IGCColorLerp);
        float4 base = d4Sample(albedo, i.texcoord9().xy);
        float3 second = d4UnpackNormal(d4Sample(tex48, i.texcoord8().zw).xy);

        D4Surface s;
        s.albedo = lerp(d4Sample(tex13, i.texcoord12().zw).rgb, base.rgb, k);
        s.roughness = lerp(d4Sample(tex113, i.texcoord9().zw).x, d4Sample(roughness, i.texcoord7().xy).x, k);
        s.metal = d4Sample(metal, i.texcoord8().xy).x;
        s.ao = d4Sample(ao, i.texcoord10().zw).x;
        s.normal = lerp(second, d4IgcNormal(i.texcoord11().xy), k);
        s.emission = 0.0;
        s.coverage = d4DitherVisible(i, d4DitherThreshold(i.position().xy));
        s.alpha = base.a;
        return s;
    }

    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        float strength = saturate(max(d4Sample(tex104, i.texcoord11().zw).x * mat(TranslucencyIntensity),
                                      mat(TranslucencyMinimumBrightness)));
        bool on = d4Sample(tex145, i.texcoord10().xy).x > 0.5;
        return d4ThinTranslucency(on, d4Sample(tex11, i.texcoord12().xy).rgb * strength);
    }
};
