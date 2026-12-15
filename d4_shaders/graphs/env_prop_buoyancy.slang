// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_vertexAnim_buoyancy`: the scene's buoyant surface
// (EnvSceneDyed) with the props' hit flash, on its colour alone: the game's
// program writes no glow.

implementing d4_shaders;

public struct EnvPropDyedFlashPlain<S : IPropSets> : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = d4DyedSurface<S>(i, d4DitherThreshold(i.position().xy));
        d4PropHitFlashOn(s, i, false);
        return s;
    }
};
