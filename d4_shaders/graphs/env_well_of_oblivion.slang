// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_global_vertanim_flutter_proximity_wellOfOblivion`: the scene's
// surface without the HSV shift (EnvSceneNoHsv), glowing through a sharpened
// emissive map, day or night, unexposed.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvSceneNoHsvDayNight<S : IPropSets> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvSceneNoHsv<S>.evaluate(i);
        float threshold = ditherThreshold(i.position().xy);
        float glow = lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), scene::wetness().x) *
                     mat(EnvEmissiveMultiplier) * env::sharpenedMask(sampleMap(tex86, S.set2(i).xy).x);
        s.emission = ditheredGlow(glow, threshold);
        return s;
    }
};
