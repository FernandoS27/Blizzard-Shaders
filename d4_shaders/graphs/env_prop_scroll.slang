// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_scroll_emissive`: EnvPropDyed's surface with
// EnvGlassScroll's highlight swept across the bounds over its glow.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvPropScrollEmissive<S : IPropSets> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float threshold = ditherThreshold(i.position().xy);
        Surface s = env::dyedSurface<S>(i, threshold);
        float glow = env::propGlow(S.set2(i).xy, threshold);
        float2 at = (i.texcoord7().yz - actor::boundsMin().yz) / (actor::boundsMax().yz - actor::boundsMin().yz);
        float highlight = mat(EmissiveAddMultiplier) * glow * sampleMap(tex204, env::glassScrollUv(at)).x;
        s.albedo += sampleMap(tex89, at).xyz * highlight;
        s.emission = (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x) * (highlight + glow);
        return s;
    }
};
