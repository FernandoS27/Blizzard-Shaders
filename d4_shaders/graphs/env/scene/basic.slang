// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The scenes' world-dyed surface without the HSV shift: the vertex-animated
// basics (wobble, breathing, rotate), the golden image's and the box-tiled one.

#include "prelude.slangh"

/// `_tilingScaleBB`: the albedo tiled by the bounding box's scale (TEXCOORD7.w).
public struct PropLayoutTiledBB : IPropLayout
{
    /// The albedo's tiling per unit of the box's scale.
    static const float kTilingPerScale = 0.17094018;

    public static env::Uvs uvs(Interpolants i)
    {
        env::Uvs u = PropLayoutAt8.uvs(i);
        u.albedo = (i.texcoord7().w * kTilingPerScale) * u.albedo;
        return u;
    }
}

/// EnvWorldDyeHsv's surface without its HSV shift, on @p S's sets.
public struct EnvSceneNoHsv<S : IPropLayout> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float threshold = ditherThreshold(i.position().xy);
        Surface s = env::standardSurface(S.uvs(i), i, threshold);
        float visible = s.coverage;
        float alpha = saturate(mat(AlphaScalar) * s.alpha);
        s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.alpha = alpha;
        return s;
    }
};

/// `scene_def_gbuff_basic_vertanim_rotate_z_alphatest_doublesided`: the same, passing
/// light through in the material's translucency colour.
public struct EnvSceneNoHsvTranslucent<S : IPropLayout> : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i) { return EnvSceneNoHsv<S>.evaluate(i); }
    public static float4 translucency(Surface s, Interpolants i)
    {
        return env::thinTranslucency(true, mat(TranslucencyColor).xyz);
    }
};
