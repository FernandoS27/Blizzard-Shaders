// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `vfx_scene_def_gbuff_basic`: the sub-normalized props' surface tinted by
// ColorTint. Its permutation with the emissive maps glows by two masks
// (tex12, tex19) and a third (tex86), and moves the sets around them.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// Without the emissive maps: EnvPropVaSub's sets.
public struct EnvVfxSceneBasic : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvPropVaSub.evaluate(i);
        s.albedo = s.albedo * mat(ColorTint).xyz;
        return s;
    }
};

public struct EnvVfxSceneEmissive : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8(), uv45 = i.texcoord9(), uv67 = i.texcoord10();
        float4 uv89 = i.texcoord11();
        Surface s = env::vaSubSurface(i, uv23.xy, uv01.zw, uv23.zw, uv45.xy, uv45.zw, i.texcoord12().xy, uv01.xy,
                                     uv89.zw);
        float mask = saturate(sampleMap(tex12, uv89.xy).x * 2.0 * sampleMap(tex19, uv67.xy).x);
        s.albedo = s.albedo * mat(ColorTint).xyz;
        s.emission = mask * mat(EnvEmissiveMultiplier) * sampleMap(tex86, uv67.zw).x;
        return s;
    }
};
