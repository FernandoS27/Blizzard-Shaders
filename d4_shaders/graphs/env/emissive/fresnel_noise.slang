// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_vertanim_noise`: the props' fresnel-noise glow
// (EnvPropFresnelNoise, graphs/env/emissive/emissive.slang) without their hit flash.

#include "prelude.slangh"
__include "graphs/env/emissive/emissive";

public struct EnvSceneFresnelNoise : IGraph
{
    public static Surface evaluate(Interpolants i) { return env::fresnelNoise(i); }
};
