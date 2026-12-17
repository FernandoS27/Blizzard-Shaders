// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_iridescence`: EnvSceneIridescence's surface with the
// props' glow and the hit flash (laid on twice, as the game does); the alpha
// is the albedo's own.

#include "prelude.slangh"
__include "graphs/env/scene/iridescence";

public struct EnvPropIridescence : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvSceneIridescence.evaluate(i);
        env::Uvs uv = PropLayoutAt7.uvs(i);
        float threshold = ditherThreshold(i.position().xy);
        s.emission = env::propGlow(uv.emissive, threshold);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = sampleMap(albedo, uv.albedo).a;
        env::propHitFlashOn(s, i);
        env::propHitFlashOn(s, i);
        return s;
    }
};
