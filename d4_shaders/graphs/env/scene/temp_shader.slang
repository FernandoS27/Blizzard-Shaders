// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_temp_shader` and `scene_temp_shader`: the placeholder material. A flat
// colour on the vertex normal, its alpha and an emissive mask from maps.

#include "prelude.slangh"

/// The albedo on TEXCOORD7.xy, the glow on its zw.
struct TempShaderLayout
{
    static float2 albedo(Interpolants i) { return i.texcoord7().xy; }
    static float2 emissive(Interpolants i) { return i.texcoord7().zw; }
};

public struct EnvTempShader : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s;
        s.albedo = mat(Color).xyz;
        s.roughness = mat(Roughness);
        s.metal = gbuffer::encodeMetal(mat(Metalness));
        s.ao = 1.0;
        s.normal = i.viewNormal();
        s.emission = sampleMap(emissiveMaskMap, TempShaderLayout.emissive(i)).x * mat(EmissiveMultiplier);
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = sampleMap(albedo, TempShaderLayout.albedo(i)).a;
        return s;
    }
};
