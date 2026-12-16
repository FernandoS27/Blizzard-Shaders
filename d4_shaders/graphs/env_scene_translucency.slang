// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_translucency`: the sub-normalized props' surface on the
// scene's sets, passing light through in its translucency map's colour (or
// the map's luma on a flat colour) where that map is bright enough.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvSceneTranslucency : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8(), uv45 = i.texcoord9();
        return env::vaSubSurface(i, uv23.xy, uv01.zw, uv23.zw, uv45.xy, uv45.zw, i.texcoord11().xy, uv01.xy,
                              i.texcoord10().zw);
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        float4 t = sampleMap(tex104, i.texcoord10().xy);
        return env::thinTranslucency(t, env::translucencyTint(t) * t.a);
    }
};
