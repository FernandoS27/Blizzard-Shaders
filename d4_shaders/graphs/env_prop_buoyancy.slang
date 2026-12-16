// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_vertexAnim_buoyancy`: the scene's buoyant surface
// (EnvSceneDyed) with the props' hit flash, on its colour alone: the game's
// program writes no glow.

implementing d4_shaders;
using namespace diablo4;

public struct EnvPropDyedFlashPlain<S : IPropSets> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = env::dyedSurface<S>(i, ditherThreshold(i.position().xy));
        env::propHitFlashOn(s, i, false);
        return s;
    }
};
