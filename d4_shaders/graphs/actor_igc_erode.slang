// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `IGC_doublesided_pbr_erode` and its `_vat`: the double-sided IGC character's
// edge-on dither, worn away by the erode map against IGCScalarFrame.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// The erode map's edge against the frame: 1 where it has worn through.
float igcErodeEdge(float2 erode)
{
    return clamp(1.0 - erode.x / clamp(mat(IGCScalarFrame), 0.00999999978, 1.10000002), 0.0, 1.0) * (1.0 - erode.y);
}

/// The double-sided IGC program's dithered edge-on fade.
float igcEdgeDither(float albedoAlpha, float3 viewDir, Interpolants i)
{
    return hairDither((saturate(abs(dot(viewDir, i.viewNormal())) * 10.0) * albedoAlpha) * mat(AlphaBrightnessGlobal),
                      i.position().xy);
}

/// The edge darkens the albedo and, less the map's second channel, is what the pass
/// keeps at or under its reference.
public struct IgcPbrErodeEdgeDither : IIgcPbrCoverage
{
    public static void apply(inout actor::Surface s, float albedoAlpha, IgcPbrUvs uv, float3 viewDir, Interpolants i)
    {
        float2 erode = sampleMap(tex87, uv.erode).xy;
        float edge = igcErodeEdge(erode);
        float darken = ((20.0 - erode.y * 21.6216202) * edge) * asfloat(0xBECCCCCCu);
        s.albedo = darken * s.albedo + s.albedo;
        s.visible = true;
        s.alpha = (edge * (1.0 - erode.y * 1.08108103)) * igcEdgeDither(albedoAlpha, viewDir, i);
    }
};

/// `_vat`: a tenth of the albedo; the dither kept where the edge is.
public struct IgcPbrErodeDark : IIgcPbrCoverage
{
    public static void apply(inout actor::Surface s, float albedoAlpha, IgcPbrUvs uv, float3 viewDir, Interpolants i)
    {
        float edge = igcErodeEdge(sampleMap(tex87, uv.erode).xy);
        s.albedo = s.albedo * 0.100000001;
        s.visible = true;
        s.alpha = igcEdgeDither(albedoAlpha, viewDir, i) * clamp(edge, 0.0, 1.0);
    }
};
