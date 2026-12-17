// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `igc_character_gbuff_lit_pbr_vat`: EnvIgcCharacter's detail maps on the
// vertex animation's later UV sets, the albedo halved, no blue noise; the
// alpha is a frame map's reveal (cut by IGCScalarFrame) under its mask.

#include "prelude.slangh"
__include "graphs/env/igc/igc";

namespace diablo4::env
{
/// EnvIgcCharacter's roughness and detail-tilted normal, its maps on the given
/// sets (the third blend scales by detailZ3 before invLen2 here, unlike there).
actor::Surface igcCharacterDetail(Interpolants i, IgcUvs uv)
{
    float3 mask = sampleMap(dyeMaskMap, uv.detailMask).rgb;
    float rough1 = toSigned(sampleMap(detailRoughnessMap1, uv.detail1).x) * mat(RoughnessIntensityDetailMap1) + mat(RoughnessOffsetDetailMap1);
    float rough2 = toSigned(sampleMap(detailRoughnessMap2, uv.detail2).x) * mat(RoughnessIntensityDetailMap2) + mat(RoughnessOffsetDetailMap2);
    float rough3 = toSigned(sampleMap(detailRoughnessMap3, uv.detail3).x) * mat(RoughnessIntensityDetailMap3) + mat(RoughnessOffsetDetailMap3);
    float rough = saturate(((mask.r * rough1 + mask.g * rough2) + mask.b * rough3) + sampleMap(roughness, uv.roughness).x);

    float3 n = unpackNormal(sampleMap(normal, uv.normal).xy);
    float3 detail1 = unpackNormal(sampleMap(detailNormalMap1, uv.detail1).xy);
    float3 detail2 = unpackNormal(sampleMap(detailNormalMap2, uv.detail2).xy);
    float3 detail3 = unpackNormal(sampleMap(detailNormalMap3, uv.detail3).xy);
    float3 nLaid = DetailNormal(n, DetailLayer(detail1.xy, mask.r, mat(NormalIntensityDetailMap1)))
                       .overStepwise(DetailLayer(detail2.xy, mask.g, mat(NormalIntensityDetailMap2)))
                       .overStepwise(DetailLayer(detail3.xy, mask.b, mat(NormalIntensityDetailMap3)))
                       .unit();

    actor::Surface s;
    s.roughness = igcContrast(rough);
    s.viewNormal = tangentToView(igcTilt(nLaid, mat(IGCOverallNormalIntensity)), i);
    return s;
}
} // namespace diablo4::env

public struct EnvIgcCharacterVat : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        IgcUvs uv = IgcUvs.characterVatAt9(i);
        actor::Surface s = env::igcCharacterDetail(i, uv);
        float4 frame = sampleMap(env::frameMap, uv.frame);
        float reveal = clamp(1.0 - frame.x / clamp(mat(IGCScalarFrame), env::kFrameScalarMin, env::kFrameScalarMax), 0.0, 1.0);

        s.albedo = sampleMap(albedo, uv.albedo).rgb * 0.5 * mat(IGCColorTint).xyz;
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = sampleMap(ao, uv.ao).x;
        s.emission = 0.0;
        s.visible = true;
        s.alpha = reveal * (1.0 - frame.y);
        return s;
    }
};

/// The colour map at a strength from the thickness map, undithered,
/// where subsurfaceMaskMap marks it.
public struct IgcCharacterVatTranslucency : IActorTranslucency
{
    public static float3 color(Interpolants i)
    {
        IgcUvs uv = IgcUvs.characterVatAt9(i);
        float strength = saturate(max(sampleMap(env::thicknessMap, uv.thickness).x * mat(TranslucencyIntensity),
                                      mat(TranslucencyMinimumBrightness)));
        return sampleMap(env::translucencyColorMap, uv.translucency).rgb * strength;
    }
    public override static bool on(Interpolants i)
    {
        return sampleMap(subsurfaceMaskMap, IgcUvs.characterVatAt9(i).translucencyMask).x > 0.5;
    }
};

/// `igc_character_gbuff_lit_pbr_erode`: the vat variant's maps one set lower,
/// the albedo whole and darkened by the alpha it is worn to (the pass keeps
/// alpha <= its reference).
public struct EnvIgcCharacterErode : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        IgcUvs uv = IgcUvs.characterVatAt8(i);
        actor::Surface s = env::igcCharacterDetail(i, uv);
        float4 frame = sampleMap(env::frameMap, uv.frame);
        float reveal = clamp(1.0 - frame.x / clamp(mat(IGCScalarFrame), env::kFrameScalarMin, env::kFrameScalarMax), 0.0, 1.0);
        float alpha = reveal * (1.0 - frame.y);
        float3 tinted = mat(IGCColorTint).xyz * sampleMap(albedo, uv.albedo).rgb;

        s.albedo = alpha * env::kErodeDarkening * tinted + tinted;
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = sampleMap(ao, uv.ao).x;
        s.emission = 0.0;
        s.visible = true;
        s.alpha = alpha;
        return s;
    }
};

/// IgcCharacterVatTranslucency one set lower.
public struct IgcCharacterErodeTranslucency : IActorTranslucency
{
    public static float3 color(Interpolants i)
    {
        IgcUvs uv = IgcUvs.characterVatAt8(i);
        float strength = saturate(max(sampleMap(env::thicknessMap, uv.thickness).x * mat(TranslucencyIntensity),
                                      mat(TranslucencyMinimumBrightness)));
        return sampleMap(env::translucencyColorMap, uv.translucency).rgb * strength;
    }
    public override static bool on(Interpolants i)
    {
        return sampleMap(subsurfaceMaskMap, IgcUvs.characterVatAt8(i).translucencyMask).x > 0.5;
    }
};
