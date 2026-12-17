// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_scroll_emissive`: EnvPropDyed's surface with
// EnvGlassScroll's highlight swept across the bounds over its glow.

#include "prelude.slangh"
__include "graphs/env/scene/glass_scroll";

public struct EnvPropScrollEmissive<S : IPropLayout> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float threshold = ditherThreshold(i.position().xy);
        Surface s = env::standardSurface(S.uvs(i), i, threshold);
        float glow = env::propGlow(S.uvs(i).emissive, threshold);
        float2 at = (GlassScrollLayout.objectYz(i) - actor::boundsMin().yz) / (actor::boundsMax().yz - actor::boundsMin().yz);
        float highlight = mat(EmissiveAddMultiplier) * glow * sampleMap(env::scrollMaskMap, env::glassScrollUv(at)).x;
        s.albedo += sampleMap(env::gradientMap, at).xyz * highlight;
        s.emission = inverseExposure() * (highlight + glow);
        return s;
    }
};
