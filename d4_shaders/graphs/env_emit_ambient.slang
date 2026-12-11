// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_emitAmbient`: no maps; the material's colour, rough and not
// metal, on the vertex normal, glowing by `Emissive`.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvSceneEmitAmbient : ID4ViewGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s;
        s.albedo = mat(Color).xyz;
        s.roughness = 1.0;
        s.metal = d4EncodeMetal(0.0);
        s.ao = 1.0;
        s.normal = i.viewNormal();
        s.emission = mat(Emissive);
        s.coverage = 1.0;
        s.alpha = 1.0;
        return s;
    }
};
