// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The one-layer directional blends masked by the appearance's bounding box
// (`*_masking_boundingBox`): the surface is dithered away below a height
// eased up through the box, and the pass's alpha test cuts it.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// 1 where the pixel shows: its world height above the box's bottom
/// (TEXCOORD7.z less .w [inferred: the box's centre height and half extent]),
/// over the Center Bias less the half extent, eased and raised to the Power,
/// against the dither's @p noise.
float d4BoxHeightMask(D4Interpolants i, float noise) { return d4BoxHeightMaskOf(i.texcoord7(), i, noise); }

/// d4BoxHeightMask with the box in @p box's zw.
float d4BoxHeightMaskOf(float4 box, D4Interpolants i, float noise)
{
    float4 r = gStatic[44];
    float3 p = i.viewPosition();
    float k = saturate((((-box.z - box.w) + r.w) + mad(r.z, p.z, mad(r.y, p.y, r.x * p.x))) /
                       (mat(EnvBoundingBoxMaskCenterBias) - box.w));
    return pow(k * k * (3.0 - k * 2.0), mat(EnvBoundingBoxMaskPower)) < noise ? 0.0 : 1.0;
}

/// EnvLayered1Fuzzy's velvet sheen over the layer at @p uv (its second set @p second).
D4Surface d4LayeredFuzzyAt(D4Interpolants i, float2 uv, float2 second)
{
    D4Layer1 layer = d4TiledLayer1(uv, second);
    D4Layered1 l = d4EnvLayered1Base(i, uv, layer);
    D4Surface s = l.s;
    float3 c = s.albedo;
    float ndv = dot(normalize(-i.viewPosition()), d4TangentToView(s.normal, i));
    float facing = lerp(ndv, 1.0, mat(EnvFuzzyShadingDirectionalInfluence));
    float rim = pow(1.0 - saturate(facing), mat(EnvFuzzyShadingPower));

    float3 coreShift = (mat(EnvFuzzyShadingCoreColor).xyz - c) * mat(EnvFuzzyShadingCoreEffect);
    float3 edgeShift = (mat(EnvFuzzyShadingEdgeColor).xyz - c) * mat(EnvFuzzyShadingEdgeEffect);
    float3 tinted = (coreShift + c) + (edgeShift - coreShift) * rim;
    float3 lit = (rim * mat(EnvFuzzyShadingEdgeEffect) + (1.0 - mat(EnvFuzzyShadingCoreEffect) * facing)) * c;
    float3 color = lerp(lit, tinted, mat(EnvColorOverrideInfluence));
    color = lerp(color, c, saturate(layer.metal + (l.mask.x < mat(LayeredEdgeMetalnessThreshold) ? 0.0 : 1.0)));
    s.albedo = d4Helltide(saturate(mat(EnvAlbedoBrightness) * color));
    return s;
}

/// `scene_def_gbuff_layered_directional_blend_fuzzy_masking_boundingBox`: the
/// fuzzy blend on the sets from TEXCOORD8; the vertex fade and the box mask
/// are the alpha.
public struct EnvLayered1FuzzyBox : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = d4LayeredFuzzyAt(i, i.texcoord8().xy, i.texcoord9().xy);
        s.alpha = s.coverage * d4BoxHeightMask(i, d4DitherNoise(i.position().xy));
        s.coverage = 1.0;
        return s;
    }
};

/// `scene_def_global_layered_directional_worldZEmissive_masking_boundingBox`:
/// the one-layer blend (its sets at TEXCOORD9.xy and TEXCOORD10.xy) laid
/// towards EnvEmissiveColor2, which glows by Emissive2, as two heights the
/// vertex program passes (TEXCOORD12.y and TEXCOORD11.z) part; the box in
/// TEXCOORD8.
public struct EnvLayered1WorldZEmissiveBox : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord9().xy;
        D4Layered1 l = d4EnvLayered1Base(i, uv, d4TiledLayer1(uv, i.texcoord10().xy));
        D4Surface s = l.s;
        float fade = clamp(mat(SecondLayerOffset) + pow(abs(i.texcoord12().y - i.texcoord11().z), mat(SecondLayerFadePower)),
                           0.0, 1.0);
        s.albedo = d4Helltide(saturate(mat(EnvAlbedoBrightness) * lerp(s.albedo, mat(EnvEmissiveColor2).xyz, fade)));
        s.emission = d4DitheredGlow(mat(Emissive2) * fade, l.threshold);
        s.alpha = s.coverage * d4BoxHeightMaskOf(i.texcoord8(), i, d4DitherNoise(i.position().xy));
        s.coverage = 1.0;
        return s;
    }
};
