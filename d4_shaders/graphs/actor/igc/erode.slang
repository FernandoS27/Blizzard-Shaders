// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `IGC_doublesided_pbr_erode` and its `_vat`: the double-sided IGC character's
// edge-on dither, worn away by the erode map against IGCScalarFrame.

#include "prelude.slangh"
__include "graphs/actor/igc/pbr";

/// The scalar frame's range, the erosion's darkening (its base and fall, -0.4 folded) and
/// the alpha's fall, and the eroded albedo.
static const float kErodeFrameMin = 0.01;
static const float kErodeFrameMax = 1.1;
static const float kErodeDarkBase = 20.0;
static const float kErodeDarkFall = 21.62162;
static const float kErodeDarkening = asfloat(0xBECCCCCCu);
static const float kErodeAlphaFall = 1.081081;
static const float kErodeAlbedo = 0.1;

/// The erode map's edge against the frame: 1 where it has worn through.
float igcErodeEdge(float2 erode)
{
    return clamp(1.0 - erode.x / clamp(mat(IGCScalarFrame), kErodeFrameMin, kErodeFrameMax), 0.0, 1.0) *
        (1.0 - erode.y);
}

/// The double-sided IGC program's dithered edge-on fade.
float igcEdgeDither(float albedoAlpha, float3 viewDir, Interpolants i)
{
    return hairDither((saturate(abs(dot(viewDir, i.viewNormal())) * kHairEdgeSharpness) * albedoAlpha) *
                      mat(AlphaBrightnessGlobal),
                      i.position().xy);
}

/// The edge darkens the albedo and, less the map's second channel, is what the pass
/// keeps at or under its reference.
public struct IgcPbrErodeEdgeDither : IIgcPbrCoverage
{
    public static void apply(inout actor::Surface s, float albedoAlpha, IgcPbrUvs uv, float3 viewDir, Interpolants i)
    {
        float2 erode = sampleMap(actor::erodeMap, uv.erode).xy;
        float edge = igcErodeEdge(erode);
        float darken = ((kErodeDarkBase - erode.y * kErodeDarkFall) * edge) * kErodeDarkening;
        s.albedo = darken * s.albedo + s.albedo;
        s.visible = true;
        s.alpha = (edge * (1.0 - erode.y * kErodeAlphaFall)) * igcEdgeDither(albedoAlpha, viewDir, i);
    }
};

/// `_vat`: a tenth of the albedo; the dither kept where the edge is.
public struct IgcPbrErodeDark : IIgcPbrCoverage
{
    public static void apply(inout actor::Surface s, float albedoAlpha, IgcPbrUvs uv, float3 viewDir, Interpolants i)
    {
        float edge = igcErodeEdge(sampleMap(actor::erodeMap, uv.erode).xy);
        s.albedo = s.albedo * kErodeAlbedo;
        s.visible = true;
        s.alpha = igcEdgeDither(albedoAlpha, viewDir, i) * clamp(edge, 0.0, 1.0);
    }
};
