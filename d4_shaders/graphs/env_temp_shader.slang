// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_temp_shader` and `scene_temp_shader`: the placeholder material. A flat
// colour on the vertex normal, its alpha and an emissive mask from maps.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvTempShader : ID4ViewGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s;
        s.albedo = mat(Color).xyz;
        s.roughness = mat(Roughness);
        s.metal = d4EncodeMetal(mat(Metalness));
        s.ao = 1.0;
        s.normal = i.viewNormal();
        s.emission = d4Sample(tex86, i.texcoord7().zw).x * mat(EmissiveMultiplier);
        s.coverage = d4DitherVisible(i, d4DitherThreshold(i.position().xy));
        s.alpha = d4Sample(albedo, i.texcoord7().xy).a;
        return s;
    }
};
