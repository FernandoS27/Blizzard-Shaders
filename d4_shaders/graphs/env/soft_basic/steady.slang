// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The props' soft breathing glow (`prop_def_gsoft_basic_emissive_pulsing_vertanim_breathing`):
// EnvPropEmissiveSteady's glow over the soft surface, without its ramp's colour.

#include "prelude.slangh"
__include "graphs/env/emissive/prop_steady";

/// The dyed albedo (no HSV shift), the standard maps, the steady glow dithered and the props'
/// hit flash; the alpha scalar's alpha faded by the soft edge.
public struct EnvSoftPropSteady : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::Uvs at = PropLayoutAt7.uvs(i);
        float4 base = sampleMap(albedo, at.albedo);
        Surface s = env::standardMaps(at, at.standard());
        s.albedo = env::softPlainAlbedo(env::dyedAlbedo(base.rgb, at.dyeMask, i));

        float threshold = ditherThreshold(i.position().xy);
        float visible = ditherVisible(i, threshold);
        float alpha = saturate(mat(AlphaScalar) * base.a);
        s.emission = ditheredGlow(env::steadyGlow(at.emissive, i), threshold);
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.alpha = alpha * env::softEdge(i);
        env::propHitFlashOn(s, i);
        return s;
    }
};
