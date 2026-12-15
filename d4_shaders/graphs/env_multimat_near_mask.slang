// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_multimat_masking_nearMask`: the multi-material surface,
// dithered away near the camera.

implementing d4_shaders;

/// The vertex fade and the near mask go into the alpha; nothing else discards.
public struct EnvSceneMultiMatNearMask : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = EnvSceneMultiMat.evaluate(i);
        s.alpha = s.coverage * d4NearMask(i, d4DitherNoise(i.position().xy));
        s.coverage = 1.0;
        return s;
    }
};
