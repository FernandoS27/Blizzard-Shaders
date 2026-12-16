// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_temp_shader` and `scene_temp_shader`: the placeholder material. A flat
// colour on the vertex normal, its alpha and an emissive mask from maps.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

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
        s.emission = sampleMap(tex86, i.texcoord7().zw).x * mat(EmissiveMultiplier);
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = sampleMap(albedo, i.texcoord7().xy).a;
        return s;
    }
};
