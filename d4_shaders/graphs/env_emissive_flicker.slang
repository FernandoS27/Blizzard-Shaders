// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_emissive_flicker`: the scene's basic emissive surface
// with the flicker always on and no exposure.

implementing d4_shaders;
using namespace diablo4;

public struct EnvSceneEmissiveFlicker : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = env::basicEmissive<GlowFlicker>(i);
        s.normal = tangentToView(s.normal, i);
        return s;
    }
};
