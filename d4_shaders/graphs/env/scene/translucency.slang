// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_translucency`: the sub-normalized props' surface on the
// scene's sets, passing light through in its translucency map's colour (or
// the map's luma on a flat colour) where that map is bright enough.

#include "prelude.slangh"
__include "graphs/env/scene/basic_translucent";

public struct EnvSceneTranslucency : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        return env::vaSubSurface(i, SceneTranslucentLayout.uvs(i).own);
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        float4 t = sampleMap(env::translucencyMap, SceneTranslucentLayout.uvs(i).translucency);
        return env::thinTranslucency(t, env::translucencyTint(t) * t.a);
    }
};
