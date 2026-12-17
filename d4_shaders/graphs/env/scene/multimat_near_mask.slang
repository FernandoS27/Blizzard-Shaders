// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_multimat_masking_nearMask`: the multi-material surface,
// dithered away near the camera.

#include "prelude.slangh"
__include "graphs/env/scene/multimat";

/// The vertex fade and the near mask go into the alpha; nothing else discards.
public struct EnvSceneMultiMatNearMask : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvSceneMultiMat.evaluate(i);
        s.alpha = s.coverage * env::nearMask(i, ditherNoise(i.position().xy));
        s.coverage = 1.0;
        return s;
    }
};
