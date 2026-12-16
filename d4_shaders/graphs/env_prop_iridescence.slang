// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_iridescence`: EnvSceneIridescence's surface with the
// props' glow and the hit flash (laid on twice, as the game does); the alpha
// is the albedo's own.

implementing d4_shaders;
using namespace diablo4;

public struct EnvPropIridescence : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvSceneIridescence.evaluate(i);
        float threshold = ditherThreshold(i.position().xy);
        s.emission = env::propGlow(i.texcoord9().xy, threshold);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = sampleMap(albedo, i.texcoord7().xy).a;
        env::propHitFlashOn(s, i);
        env::propHitFlashOn(s, i);
        return s;
    }
};
