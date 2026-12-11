// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_emissive_flicker`: the scene's basic emissive surface
// with the flicker always on and no exposure.

implementing d4_shaders;

public struct EnvSceneEmissiveFlicker : ID4ViewGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = d4BasicEmissive<GlowFlicker>(i);
        s.normal = d4TangentToView(s.normal, i);
        return s;
    }
};
