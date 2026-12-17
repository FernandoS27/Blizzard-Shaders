// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_global_vertanim_flutter_proximity_wellOfOblivion`: the scene's
// surface without the HSV shift (EnvSceneNoHsv), glowing through a sharpened
// emissive map, day or night, unexposed.

#include "prelude.slangh"
__include "graphs/env/scene/basic";

public struct EnvSceneNoHsvDayNight<S : IPropLayout> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvSceneNoHsv<S>.evaluate(i);
        float threshold = ditherThreshold(i.position().xy);
        float glow = dayNightEmissive() * mat(EnvEmissiveMultiplier) * env::sharpenedMask(sampleMap(emissiveMaskMap, S.uvs(i).emissive).x);
        s.emission = ditheredGlow(glow, threshold);
        return s;
    }
};
