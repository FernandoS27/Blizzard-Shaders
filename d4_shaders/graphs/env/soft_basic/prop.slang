// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The props' soft surfaces (`prop_def_gsoft_basic` and its two-sided form, `_vao`).

#include "prelude.slangh"

/// EnvSoftWorldDyeHsv's surface with the props' hit flash; no emissive map.
public struct EnvSoftPropBasic : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::Uvs at = PropLayoutAt7.uvs(i);
        float4 base = sampleMap(albedo, at.albedo);
        Surface s = env::standardMaps(at, at.standard());
        s.albedo = env::softAlbedo(env::dyedAlbedo(base.rgb, at.dyeMask, i), base.a);

        float threshold = ditherThreshold(i.position().xy);
        float visible = ditherVisible(i, threshold);
        float alpha = saturate(mat(AlphaScalar) * base.a);
        s.emission = env::softGlow(threshold <= 0.0 ? kGlowFloor : 0.0);
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.alpha = alpha;
        env::propHitFlashOn(s, i);
        return s;
    }
};

/// `prop_def_gsoft_basic_vao`: the dyed albedo without an HSV shift, the occlusion darkened by
/// the vertex's (COLOR0.x), the glow floor alone; no hit flash.
public struct EnvSoftPropVao : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::Uvs at = PropLayoutAt7.uvs(i);
        float4 base = sampleMap(albedo, at.albedo);
        Surface s = env::standardMaps(at, at.standard());
        s.albedo = env::softPlainAlbedo(env::dyedAlbedo(base.rgb, at.dyeMask, i));
        s.ao = min(s.ao, i.color0().x);

        float threshold = ditherThreshold(i.position().xy);
        float visible = ditherVisible(i, threshold);
        float alpha = saturate(mat(AlphaScalar) * base.a);
        s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.alpha = alpha;
        return s;
    }
};
