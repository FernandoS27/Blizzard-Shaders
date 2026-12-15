// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_absoluteBasic`: no maps, every channel a material value.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// RT2.y holds the metalness in its top three bits and the specular
/// reflectance in the five below.
public struct EnvSceneAbsoluteBasic : ID4ViewGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s;
        s.albedo = mat(Color).xyz;
        s.roughness = mat(Roughness);
        s.metal = round(mat(SpecularReflectance) * 31.0) * 0.00392156886 + round(mat(Metalness) * 7.0) * 0.125490203;
        s.ao = 1.0;
        s.normal = i.viewNormal();
        s.emission = mat(EnvEmissive);
        s.coverage = 1.0;
        s.alpha = 1.0;
        return s;
    }
};
