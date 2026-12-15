// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_iridescence`: EnvSceneIridescence's surface with the
// props' glow and the hit flash (laid on twice, as the game does); the alpha
// is the albedo's own.

implementing d4_shaders;

public struct EnvPropIridescence : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = EnvSceneIridescence.evaluate(i);
        float threshold = d4DitherThreshold(i.position().xy);
        s.emission = d4PropGlow(i.texcoord9().xy, threshold);
        s.coverage = d4DitherVisible(i, threshold);
        s.alpha = d4Sample(albedo, i.texcoord7().xy).a;
        d4PropHitFlashOn(s, i);
        d4PropHitFlashOn(s, i);
        return s;
    }
};
