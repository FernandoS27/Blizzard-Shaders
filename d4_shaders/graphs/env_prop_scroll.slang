// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_scroll_emissive`: EnvPropDyed's surface with
// EnvGlassScroll's highlight swept across the bounds over its glow.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvPropScrollEmissive<S : IPropSets> : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float threshold = d4DitherThreshold(i.position().xy);
        D4Surface s = d4DyedSurface<S>(i, threshold);
        float glow = d4PropGlow(S.set2(i).xy, threshold);
        float2 at = (i.texcoord7().yz - d4BoundsMin().yz) / (d4BoundsMax().yz - d4BoundsMin().yz);
        float highlight = mat(EmissiveAddMultiplier) * glow * d4Sample(tex204, d4GlassScrollUv(at)).x;
        s.albedo += d4Sample(tex89, at).xyz * highlight;
        s.emission = (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x) * (highlight + glow);
        return s;
    }
};
