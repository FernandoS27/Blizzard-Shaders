// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The fuzzy soft surfaces (`prop_def_gsoft_basic_fuzzy_alphaControl_dissolve`, the scenes'
// banner): the scenes' velvet surface, its alpha the soft edge and the velvet edge's mask (and
// the props' dissolve's keep).

#include "prelude.slangh"
__include "graphs/env/prop/dissolve";

/// sceneFuzzyOn on DissolvePropUvs.basic's maps with the props' hit flash. The alpha (tested
/// and blended by) is the dissolve's keep, twice, times the fuzzy coverage, times the soft
/// edge and the velvet edge's mask (each its share) where EnvColorTextureAlphaInfluence says.
public struct EnvSoftPropFuzzyDissolve : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        DissolvePropUvs uv = DissolvePropUvs.basic(i);
        env::Dissolve d = env::dissolve(i, uv.dissolve);
        float keep = d.value < d.progress ? 1.0 : 0.0;
        float threshold = ditherThreshold(i.position().xy);
        Surface s = env::sceneFuzzyOn(uv.maps, i, threshold, ditherVisible(i, threshold));

        float velvet = lerp(1.0, env::fuzzyRimMask(uv.maps, i), mat(EnvFuzzyMaskAlphaInfluence));
        s.alpha = keep * keep * s.coverage * lerp(1.0, env::softEdge(i) * velvet, mat(EnvColorTextureAlphaInfluence));
        s.coverage = 1.0;
        env::propHitFlashOn(s, i);
        return s;
    }
};

/// `scene_def_gsoft_basic_fuzzy_vertanim_banner_alphaControl`: sceneFuzzyOn on PropLayoutAt8's
/// maps, its alpha (blended by) the soft edge times the velvet edge's mask, its share
/// EnvFuzzyMaskAlphaInfluence.
public struct EnvSoftFuzzyBanner : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::Uvs maps = PropLayoutAt8.uvs(i);
        float threshold = ditherThreshold(i.position().xy);
        Surface s = env::sceneFuzzyOn(maps, i, threshold, ditherVisible(i, threshold));
        s.alpha = env::softEdge(i) * lerp(1.0, env::fuzzyRimMask(maps, i), mat(EnvFuzzyMaskAlphaInfluence));
        return s;
    }
};
