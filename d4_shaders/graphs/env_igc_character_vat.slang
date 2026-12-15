// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `igc_character_gbuff_lit_pbr_vat`: EnvIgcCharacter's detail maps on the
// vertex animation's later UV sets, the albedo halved, no blue noise; the
// alpha is a frame map's reveal (cut by IGCScalarFrame) under its mask.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// EnvIgcCharacter's roughness and detail-tilted normal, its maps on the given
/// sets (the third blend scales by z3 before rs2 here, unlike there).
D4ActorSurface d4IgcCharacterDetail(D4Interpolants i, float2 maskUv, float2 uv1, float2 uv2, float2 uv3, float2 normalUv)
{
    float3 m = d4Sample(tex54, maskUv).rgb;
    float r1 = (d4Sample(tex218, uv1).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap1) + mat(RoughnessOffsetDetailMap1);
    float r2 = (d4Sample(tex219, uv2).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap2) + mat(RoughnessOffsetDetailMap2);
    float r3 = (d4Sample(tex220, uv3).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap3) + mat(RoughnessOffsetDetailMap3);
    float rough = saturate(((m.r * r1 + m.g * r2) + m.b * r3) + d4Sample(roughness, i.texcoord7().xy).x);

    float3 n = d4UnpackNormal(d4Sample(normal, normalUv).xy);
    float3 d1 = d4UnpackNormal(d4Sample(tex212, uv1).xy);
    float3 d2 = d4UnpackNormal(d4Sample(tex213, uv2).xy);
    float3 d3 = d4UnpackNormal(d4Sample(tex214, uv3).xy);
    float z1 = (d1.z - 1.0) * m.r + 1.0;
    float k1 = mat(NormalIntensityDetailMap1) * m.r;
    float3 b1 = float3(n.xy * z1 + k1 * d1.xy * n.z, n.z * z1);
    float rs1 = rsqrt(dot(b1, b1));
    float n1z = rs1 * b1.z;
    float z2 = (d2.z - 1.0) * m.g + 1.0;
    float k2 = mat(NormalIntensityDetailMap2) * m.g;
    float3 b2 = float3(b1.xy * z2 * rs1 + k2 * d2.xy * n1z, n1z * z2);
    float rs2 = rsqrt(dot(b2, b2));
    float n2z = rs2 * b2.z;
    float z3 = (d3.z - 1.0) * m.b + 1.0;
    float k3 = mat(NormalIntensityDetailMap3) * m.b;
    float3 b3 = float3(b2.xy * z3 * rs2 + k3 * d3.xy * n2z, n2z * z3);

    D4ActorSurface s;
    s.roughness = d4IgcContrast(rough);
    s.viewNormal = d4TangentToView(d4IgcTilt(normalize(b3), mat(IGCOverallNormalIntensity)), i);
    return s;
}

public struct EnvIgcCharacterVat : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float4 uv9 = i.texcoord9(), uv10 = i.texcoord10(), uv11 = i.texcoord11(), uv12 = i.texcoord12(),
               uv13 = i.texcoord13();
        D4ActorSurface s = d4IgcCharacterDetail(i, uv12.zw, uv11.zw, uv12.xy, uv13.xy, uv11.xy);
        float4 frame = d4Sample(tex87, uv13.zw);
        float reveal = clamp(1.0 - frame.x / clamp(mat(IGCScalarFrame), 0.00999999978, 1.10000002), 0.0, 1.0);

        s.albedo = d4Sample(albedo, uv9.zw).rgb * 0.5 * mat(IGCColorTint).xyz;
        s.metal = d4Sample(metal, uv9.xy).x;
        s.ao = d4Sample(ao, uv10.zw).x;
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
    public static float3 color(D4Interpolants i)
    {
        float4 uv14 = i.texcoord14();
        float t = saturate(max(d4Sample(tex104, uv14.xy).x * mat(TranslucencyIntensity),
                               mat(TranslucencyMinimumBrightness)));
        return d4Sample(tex11, uv14.zw).rgb * t;
    }
    public static bool on(D4Interpolants i) { return d4Sample(tex145, i.texcoord10().xy).x > 0.5; }
};

/// `igc_character_gbuff_lit_pbr_erode`: the vat variant's maps one set lower,
/// the albedo whole and darkened by the alpha it is worn to (the pass keeps
/// alpha <= its reference).
public struct EnvIgcCharacterErode : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float4 uv8 = i.texcoord8(), uv9 = i.texcoord9(), uv10 = i.texcoord10(), uv11 = i.texcoord11(),
               uv12 = i.texcoord12();
        D4ActorSurface s = d4IgcCharacterDetail(i, uv11.zw, uv10.zw, uv11.xy, uv12.xy, uv10.xy);
        float4 frame = d4Sample(tex87, uv12.zw);
        float reveal = clamp(1.0 - frame.x / clamp(mat(IGCScalarFrame), 0.00999999978, 1.10000002), 0.0, 1.0);
        float alpha = reveal * (1.0 - frame.y);
        float3 c = mat(IGCColorTint).xyz * d4Sample(albedo, uv8.zw).rgb;

        s.albedo = alpha * asfloat(0xC0FFFFFFu) * c + c;
        s.metal = d4Sample(metal, uv8.xy).x;
        s.ao = d4Sample(ao, uv9.zw).x;
        s.emission = 0.0;
        s.visible = true;
        s.alpha = alpha;
        return s;
    }
};

/// IgcCharacterVatTranslucency one set lower.
public struct IgcCharacterErodeTranslucency : IActorTranslucency
{
    public static float3 color(D4Interpolants i)
    {
        float4 uv13 = i.texcoord13();
        float t = saturate(max(d4Sample(tex104, uv13.xy).x * mat(TranslucencyIntensity),
                               mat(TranslucencyMinimumBrightness)));
        return d4Sample(tex11, uv13.zw).rgb * t;
    }
    public static bool on(D4Interpolants i) { return d4Sample(tex145, i.texcoord9().xy).x > 0.5; }
};
