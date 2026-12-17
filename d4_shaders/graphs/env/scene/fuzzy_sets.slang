// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The scenes' fuzzy surfaces: `scene_def_gbuff_basic_fuzzy` (and the props'), the
// world-dyed scene surface with EnvLayered1Fuzzy's velvet sheen, metal keeping its
// own colour; the same on other UV sets (`_vertanim_banner`); and
// `_masking_boundingBox`, which a sphere's height (TEXCOORD7) dithers out.

#include "prelude.slangh"

public struct EnvSceneFuzzySets<S : IPropLayout> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float threshold = ditherThreshold(i.position().xy);
        return env::sceneFuzzyOn(S.uvs(i), i, threshold, ditherVisible(i, threshold));
    }
};

public typealias EnvSceneFuzzy = EnvSceneFuzzySets<PropLayoutAt7>;

/// The bounding sphere the box mask measures from (centre, radius).
struct FuzzyBoxUvs
{
    static float4 sphere(Interpolants i) { return i.texcoord7(); }
}

/// Kept where the smoothstepped height above the sphere's base (its centre
/// z less its radius, up to EnvBoundingBoxMaskCenterBias), raised to a power,
/// outruns the dither; the alpha test takes the kept coverage times the alpha.
public struct EnvSceneFuzzyBoxMask : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 sphere = FuzzyBoxUvs.sphere(i);
        float4x4 m = scene::inverseView();
        float height = ((-sphere.z - sphere.w) + m[2].w) + mul((float3x3)m, i.viewPosition()).z;
        float t = saturate(height / (mat(EnvBoundingBoxMaskCenterBias) - sphere.w));
        float mask = pow(smoothCurve(t), mat(EnvBoundingBoxMaskPower));
        float keep = mask < ditherNoise(i.position().xy) ? 0.0 : 1.0;

        float threshold = ditherThreshold(i.position().xy);
        Surface s = env::sceneFuzzyOn(PropLayoutAt8.uvs(i), i, threshold, ditherVisible(i, threshold) * keep);
        s.alpha = s.coverage * s.alpha;
        s.coverage = 1.0;
        return s;
    }
};
