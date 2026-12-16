// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `igc_character_gbuff_lit_pbr_vat`: EnvIgcCharacter's detail maps on the
// vertex animation's later UV sets, the albedo halved, no blue noise; the
// alpha is a frame map's reveal (cut by IGCScalarFrame) under its mask.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

namespace diablo4::env
{
/// EnvIgcCharacter's roughness and detail-tilted normal, its maps on the given
/// sets (the third blend scales by detailZ3 before invLen2 here, unlike there).
actor::Surface igcCharacterDetail(Interpolants i, float2 maskUv, float2 uv1, float2 uv2, float2 uv3, float2 normalUv)
{
    float3 mask = sampleMap(tex54, maskUv).rgb;
    float rough1 = (sampleMap(tex218, uv1).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap1) + mat(RoughnessOffsetDetailMap1);
    float rough2 = (sampleMap(tex219, uv2).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap2) + mat(RoughnessOffsetDetailMap2);
    float rough3 = (sampleMap(tex220, uv3).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap3) + mat(RoughnessOffsetDetailMap3);
    float rough = saturate(((mask.r * rough1 + mask.g * rough2) + mask.b * rough3) + sampleMap(roughness, i.texcoord7().xy).x);

    float3 n = unpackNormal(sampleMap(normal, normalUv).xy);
    float3 detail1 = unpackNormal(sampleMap(tex212, uv1).xy);
    float3 detail2 = unpackNormal(sampleMap(tex213, uv2).xy);
    float3 detail3 = unpackNormal(sampleMap(tex214, uv3).xy);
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
        float4 uv9 = i.texcoord9(), uv10 = i.texcoord10(), uv11 = i.texcoord11(), uv12 = i.texcoord12(),
               uv13 = i.texcoord13();
        actor::Surface s = env::igcCharacterDetail(i, uv12.zw, uv11.zw, uv12.xy, uv13.xy, uv11.xy);
        float4 frame = sampleMap(tex87, uv13.zw);
        float reveal = clamp(1.0 - frame.x / clamp(mat(IGCScalarFrame), 0.00999999978, 1.10000002), 0.0, 1.0);

        s.albedo = sampleMap(albedo, uv9.zw).rgb * 0.5 * mat(IGCColorTint).xyz;
        s.metal = sampleMap(metal, uv9.xy).x;
        s.ao = sampleMap(ao, uv10.zw).x;
        s.emission = 0.0;
        s.visible = true;
        s.alpha = reveal * (1.0 - frame.y);
        return s;
    }
};

/// The colour map (tex11) at a strength from the thickness map, undithered,
/// where tex145 marks it.
public struct IgcCharacterVatTranslucency : IActorTranslucency
{
    public static float3 color(Interpolants i)
    {
        float4 uv14 = i.texcoord14();
        float strength = saturate(max(sampleMap(tex104, uv14.xy).x * mat(TranslucencyIntensity),
                                      mat(TranslucencyMinimumBrightness)));
        return sampleMap(tex11, uv14.zw).rgb * strength;
    }
    public override static bool on(Interpolants i) { return sampleMap(tex145, i.texcoord10().xy).x > 0.5; }
};

/// `igc_character_gbuff_lit_pbr_erode`: the vat variant's maps one set lower,
/// the albedo whole and darkened by the alpha it is worn to (the pass keeps
/// alpha <= its reference).
public struct EnvIgcCharacterErode : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float4 uv8 = i.texcoord8(), uv9 = i.texcoord9(), uv10 = i.texcoord10(), uv11 = i.texcoord11(),
               uv12 = i.texcoord12();
        actor::Surface s = env::igcCharacterDetail(i, uv11.zw, uv10.zw, uv11.xy, uv12.xy, uv10.xy);
        float4 frame = sampleMap(tex87, uv12.zw);
        float reveal = clamp(1.0 - frame.x / clamp(mat(IGCScalarFrame), 0.00999999978, 1.10000002), 0.0, 1.0);
        float alpha = reveal * (1.0 - frame.y);
        float3 tinted = mat(IGCColorTint).xyz * sampleMap(albedo, uv8.zw).rgb;

        s.albedo = alpha * asfloat(0xC0FFFFFFu) * tinted + tinted;
        s.metal = sampleMap(metal, uv8.xy).x;
        s.ao = sampleMap(ao, uv9.zw).x;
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
        float4 uv13 = i.texcoord13();
        float strength = saturate(max(sampleMap(tex104, uv13.xy).x * mat(TranslucencyIntensity),
                                      mat(TranslucencyMinimumBrightness)));
        return sampleMap(tex11, uv13.zw).rgb * strength;
    }
    public override static bool on(Interpolants i) { return sampleMap(tex145, i.texcoord9().xy).x > 0.5; }
};
