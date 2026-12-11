// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `igc_character_gbuff_lit_pbr_2sided` and `_alphaClip_2sided`: the IGC
// character (EnvIgcCharacter) one UV set up, an emissive map on either first
// set, no AO reduction, and a translucency thickness the blue noise leaves alone.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// Where the two-sided programs read the translucency's maps, and their alpha.
public interface IIgcCharacterSides
{
    static float2 thicknessUv(D4Interpolants i);
    static float2 colorUv(D4Interpolants i);
    static float alpha(D4Interpolants i);
}

public struct IgcCharacterSidesOpaque : IIgcCharacterSides
{
    public static float2 thicknessUv(D4Interpolants i) { return i.texcoord13().zw; }
    public static float2 colorUv(D4Interpolants i) { return i.texcoord14().xy; }
    public static float alpha(D4Interpolants i) { return 1.0; }
};

/// The alpha map (tex87) on TEXCOORD13.zw pushes the translucency's maps up.
public struct IgcCharacterSidesClip : IIgcCharacterSides
{
    public static float2 thicknessUv(D4Interpolants i) { return i.texcoord14().xy; }
    public static float2 colorUv(D4Interpolants i) { return i.texcoord14().zw; }
    public static float alpha(D4Interpolants i) { return d4Sample(tex87, i.texcoord13().zw).x; }
};

public struct EnvIgcCharacter2Sided<L : IIgcCharacterSides> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float4 uv9 = i.texcoord9(), uv10 = i.texcoord10(), uv11 = i.texcoord11(), uv12 = i.texcoord12(),
               uv13 = i.texcoord13();
        float3 m = d4Sample(tex54, uv12.zw).rgb;
        float r1 = (d4Sample(tex218, uv11.zw).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap1) +
                   mat(RoughnessOffsetDetailMap1);
        float r2 = (d4Sample(tex219, uv12.xy).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap2) +
                   mat(RoughnessOffsetDetailMap2);
        float r3 = (d4Sample(tex220, uv13.xy).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap3) +
                   mat(RoughnessOffsetDetailMap3);
        float rough = saturate(((m.r * r1 + m.g * r2) + m.b * r3) + d4Sample(roughness, i.texcoord7().xy).x);

        // As EnvIgcCharacter (each blend leaves its normal unnormalised for the next's
        // rsqrt), but the second and third blends scale in the other order.
        float3 n = d4UnpackNormal(d4Sample(normal, uv11.xy).xy);
        float3 d1 = d4UnpackNormal(d4Sample(tex212, uv11.zw).xy);
        float3 d2 = d4UnpackNormal(d4Sample(tex213, uv12.xy).xy);
        float3 d3 = d4UnpackNormal(d4Sample(tex214, uv13.xy).xy);
        float z1 = (d1.z - 1.0) * m.r + 1.0;
        float k1 = mat(NormalIntensityDetailMap1) * m.r;
        float3 b1 = float3(n.xy * z1 + k1 * d1.xy * n.z, n.z * z1);
        float rs1 = rsqrt(dot(b1, b1));
        float n1z = rs1 * b1.z;
        float z2 = (d2.z - 1.0) * m.g + 1.0;
        float k2 = mat(NormalIntensityDetailMap2) * m.g;
        float3 b2 = float3(rs1 * z2 * b1.xy + k2 * d2.xy * n1z, n1z * z2);
        float rs2 = rsqrt(dot(b2, b2));
        float n2z = rs2 * b2.z;
        float z3 = (d3.z - 1.0) * m.b + 1.0;
        float k3 = mat(NormalIntensityDetailMap3) * m.b;
        float3 b3 = float3(b2.xy * z3 * rs2 + k3 * d3.xy * n2z, n2z * z3);

        float2 emissiveUv = mat(ZSwitchUVsetsEmissive) == 1.0 ? i.texcoord8().xy : i.texcoord7().xy;
        D4ActorSurface s;
        s.albedo = mat(IGCColorTint).xyz * d4Sample(albedo, uv10.xy).rgb;
        s.roughness = d4IgcContrast(rough);
        s.metal = d4Sample(metal, uv9.xy).x;
        s.ao = d4Sample(ao, uv10.zw).x;
        s.viewNormal = d4TangentToView(d4IgcTilt(normalize(b3), mat(IGCOverallNormalIntensity)), i);
        s.emission = d4Sample(tex86, emissiveUv).x;
        s.visible = true;
        s.alpha = L.alpha(i);
        return s;
    }
};

/// The colour map (tex11) at a strength from the thickness map, where tex145 marks it.
public struct IgcCharacter2SidedTranslucency<L : IIgcCharacterSides> : IActorTranslucency
{
    public static float3 color(D4Interpolants i)
    {
        float t = saturate(max(d4Sample(tex104, L.thicknessUv(i)).x * mat(TranslucencyIntensity),
                               mat(TranslucencyMinimumBrightness)));
        return d4Sample(tex11, L.colorUv(i)).rgb * t;
    }
    public static bool on(D4Interpolants i) { return d4Sample(tex145, i.texcoord9().zw).x > 0.5; }
};
