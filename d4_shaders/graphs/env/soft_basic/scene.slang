// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The scenes' soft surfaces (`scene_def_gsoft_basic`, `_ditheredAlpha_alphaTested`), laid over
// the G-buffer by roots/blend/gbuffer_blend_ps.slang.

#include "prelude.slangh"

/// EnvWorldDyeHsv's surface with the soft form's order: the HSV shift on the dyed albedo
/// first, then the brightness and Helltide's desaturation; the glow unexposed where
/// ENVEmissiveExposureCompensation says.
public struct EnvSoftWorldDyeHsv : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::Uvs at = PropLayoutAt7.uvs(i);
        float4 base = sampleMap(albedo, at.albedo);
        float3 color = env::softAlbedo(env::dyedAlbedo(base.rgb, at.dyeMask, i), base.a);

        float2 uv = at.standard();
        float threshold = ditherThreshold(i.position().xy);
        float visible = i.color0().x >= threshold ? 1.0 : 0.0;
        float alpha = saturate(mat(AlphaScalar) * base.a);

        Surface s = env::standardMaps(at, uv);
        s.albedo = color;
        s.emission = env::softGlow(threshold <= 0.0 ? kGlowFloor : 0.0);
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.alpha = alpha;
        return s;
    }
};

/// `scene_def_gsoft_ditheredAlpha_alphaTested`: EnvSoftWorldDyeHsv's surface with the glow floor
/// as it is; its alpha (tested and blended by) the soft edge, dithered to 0 or 1 where
/// EnableDitheredAlpha says.
public struct EnvSoftDitheredAlpha : IGraph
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
        float soft = env::softEdge(i);
        s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.alpha = lerp(soft, soft >= threshold ? 1.0 : 0.0, mat(EnableDitheredAlpha));
        return s;
    }
};
