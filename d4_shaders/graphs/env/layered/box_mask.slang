// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The one-layer directional blends masked by the appearance's bounding box
// (`*_masking_boundingBox`): the surface is dithered away below a height
// eased up through the box, and the pass's alpha test cuts it.

#include "prelude.slangh"
__include "graphs/env/layered/one_dir";

namespace diablo4::env
{

/// EnvLayered1Fuzzy's velvet sheen over the layer at @p sets.
Surface layeredFuzzyAt(Interpolants i, Layered1Layout sets)
{
    Layer1 layer = sets.layer();
    Layered1 l = layered1Base(i, sets.mask, layer);
    Surface s = l.s;
    float3 c = s.albedo;
    float ndv = dot(normalize(-i.viewPosition()), tangentToView(s.normal, i));
    float facing = lerp(ndv, 1.0, mat(EnvFuzzyShadingDirectionalInfluence));
    float rim = pow(1.0 - saturate(facing), mat(EnvFuzzyShadingPower));

    float3 coreShift = (mat(EnvFuzzyShadingCoreColor).xyz - c) * mat(EnvFuzzyShadingCoreEffect);
    float3 edgeShift = (mat(EnvFuzzyShadingEdgeColor).xyz - c) * mat(EnvFuzzyShadingEdgeEffect);
    float3 tinted = (coreShift + c) + (edgeShift - coreShift) * rim;
    float3 lit = (rim * mat(EnvFuzzyShadingEdgeEffect) + (1.0 - mat(EnvFuzzyShadingCoreEffect) * facing)) * c;
    float3 color = lerp(lit, tinted, mat(EnvColorOverrideInfluence));
    color = lerp(color, c, saturate(layer.metal + (l.mask.x < mat(LayeredEdgeMetalnessThreshold) ? 0.0 : 1.0)));
    s.albedo = helltide(saturate(mat(EnvAlbedoBrightness) * color));
    return s;
}
} // namespace diablo4::env

/// `scene_def_gbuff_layered_directional_blend_fuzzy_masking_boundingBox`: the
/// fuzzy blend on the sets from TEXCOORD8; the vertex fade and the box mask
/// are the alpha.
public struct EnvLayered1FuzzyBox : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = env::layeredFuzzyAt(i, Layered1Layout.at8(i));
        s.alpha = s.coverage * env::boxHeightMask(i, ditherNoise(i.position().xy));
        s.coverage = 1.0;
        return s;
    }
};

/// `scene_def_global_layered_directional_worldZEmissive_masking_boundingBox`:
/// the one-layer blend (its sets at TEXCOORD9.xy and TEXCOORD10.xy) laid
/// towards EnvEmissiveColor2, which glows by Emissive2, as two heights the
/// vertex program passes (TEXCOORD12.y and TEXCOORD11.z) part; the box in
/// TEXCOORD8.
public struct EnvLayered1WorldZEmissiveBox : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::Layered1 l = env::layered1Of(i, Layered1Layout.at9(i));
        Surface s = l.s;
        float fade = clamp(mat(SecondLayerOffset) + pow(abs(Layered1Layout.heightGap(i)), mat(SecondLayerFadePower)), 0.0, 1.0);
        s.albedo = env::helltide(saturate(mat(EnvAlbedoBrightness) * lerp(s.albedo, mat(EnvEmissiveColor2).xyz, fade)));
        s.emission = ditheredGlow(mat(Emissive2) * fade, l.threshold);
        s.alpha = s.coverage * env::boxHeightMaskOf(BoxMaskUvs.boxAt8(i), i, ditherNoise(i.position().xy));
        s.coverage = 1.0;
        return s;
    }
};
