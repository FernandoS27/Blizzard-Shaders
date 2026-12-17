// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The world-dyed surfaces whose alpha the blue noise eats into
// (`scene_def_gbuff_basic_bluenoise_alphatest_doublesided`, the props'
// `_SecondAlpha`): no HSV shift, no hit flash, the emissive map.

#include "prelude.slangh"

/// A blue-noise program's maps: the albedo and occlusion sets on TEXCOORD7 and 8,
/// then where each puts the dye's mask, the glow and the second alpha map.
public struct BlueNoiseUvs
{
    public env::Uvs maps;
    public float2 secondAlpha;

    /// The plain one's: the dye's mask on TEXCOORD8.zw, the glow on 9.xy.
    public static BlueNoiseUvs plain(Interpolants i)
    {
        BlueNoiseUvs u;
        u.maps = PropLayoutAt7.uvs(i);
        return u;
    }

    /// The second alpha's: its map on TEXCOORD8.zw, the dye's mask and glow on 9.
    public static BlueNoiseUvs withSecondAlpha(Interpolants i)
    {
        BlueNoiseUvs u;
        split(i.texcoord7(), u.maps.albedo, u.maps.aoSecond);
        split(i.texcoord8(), u.maps.aoThird, u.secondAlpha);
        split(i.texcoord9(), u.maps.dyeMask, u.maps.emissive);
        return u;
    }
}

/// What sets the blue-noise programs apart: their maps, and what else masks their
/// alpha and coverage.
public interface IBlueNoiseVariant
{
    static BlueNoiseUvs uvs(Interpolants i);
    static float alpha(float alpha, BlueNoiseUvs uv);
    static float coverage(float threshold, Interpolants i);
}

public struct BlueNoisePlain : IBlueNoiseVariant
{
    public static BlueNoiseUvs uvs(Interpolants i) { return BlueNoiseUvs.plain(i); }
    public static float alpha(float alpha, BlueNoiseUvs uv) { return alpha; }
    public static float coverage(float threshold, Interpolants i) { return ditherVisible(i, threshold); }
};

/// `_SecondAlpha`: a second alpha map multiplies it.
public struct BlueNoiseSecondAlpha : IBlueNoiseVariant
{
    public static BlueNoiseUvs uvs(Interpolants i) { return BlueNoiseUvs.withSecondAlpha(i); }
    public static float alpha(float alpha, BlueNoiseUvs uv) { return sampleMap(env::secondAlphaMap, uv.secondAlpha).x * alpha; }
    public static float coverage(float threshold, Interpolants i) { return ditherVisible(i, threshold); }
};

/// `_SecondAlpha_doubleside`: the same without the vertex fade (no vertex colour).
public struct BlueNoiseSecondAlphaUnfaded : IBlueNoiseVariant
{
    public static BlueNoiseUvs uvs(Interpolants i) { return BlueNoiseSecondAlpha.uvs(i); }
    public static float alpha(float alpha, BlueNoiseUvs uv) { return BlueNoiseSecondAlpha.alpha(alpha, uv); }
    public static float coverage(float threshold, Interpolants i) { return 1.0; }
};

public struct EnvBlueNoiseDyed<L : IBlueNoiseVariant> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        BlueNoiseUvs uv = L.uvs(i);
        float threshold = ditherThreshold(i.position().xy);
        Surface s = env::standardSurface(uv.maps, i, threshold);
        s.emission = env::propGlow(uv.maps.emissive, threshold);
        s.coverage = L.coverage(threshold, i);
        s.alpha = L.alpha(saturate(blueNoiseAlphaCut(ditherNoise(i.position().xy)) + s.alpha), uv);
        return s;
    }
};
