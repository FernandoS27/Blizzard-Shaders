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
        float3 mask = d4Sample(tex54, uv12.zw).rgb;
        float rough1 = (d4Sample(tex218, uv11.zw).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap1) +
                       mat(RoughnessOffsetDetailMap1);
        float rough2 = (d4Sample(tex219, uv12.xy).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap2) +
                       mat(RoughnessOffsetDetailMap2);
        float rough3 = (d4Sample(tex220, uv13.xy).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap3) +
                       mat(RoughnessOffsetDetailMap3);
        float rough = saturate(((mask.r * rough1 + mask.g * rough2) + mask.b * rough3) + d4Sample(roughness, i.texcoord7().xy).x);

        // As EnvIgcCharacter (each blend leaves its normal unnormalised for the next's
        // rsqrt), but the second and third blends scale in the other order.
        float3 n = d4UnpackNormal(d4Sample(normal, uv11.xy).xy);
        float3 detail1 = d4UnpackNormal(d4Sample(tex212, uv11.zw).xy);
        float3 detail2 = d4UnpackNormal(d4Sample(tex213, uv12.xy).xy);
        float3 detail3 = d4UnpackNormal(d4Sample(tex214, uv13.xy).xy);
        float3 nLaid = D4DetailNormal(n, D4DetailLayer(detail1.xy, mask.r, mat(NormalIntensityDetailMap1)))
                           .over(D4DetailLayer(detail2.xy, mask.g, mat(NormalIntensityDetailMap2)))
                           .overStepwise(D4DetailLayer(detail3.xy, mask.b, mat(NormalIntensityDetailMap3)))
                           .unit();

        float2 emissiveUv = mat(ZSwitchUVsetsEmissive) == 1.0 ? i.texcoord8().xy : i.texcoord7().xy;
        D4ActorSurface s;
        s.albedo = mat(IGCColorTint).xyz * d4Sample(albedo, uv10.xy).rgb;
        s.roughness = d4IgcContrast(rough);
        s.metal = d4Sample(metal, uv9.xy).x;
        s.ao = d4Sample(ao, uv10.zw).x;
        s.viewNormal = d4TangentToView(d4IgcTilt(nLaid, mat(IGCOverallNormalIntensity)), i);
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
        float strength = saturate(max(d4Sample(tex104, L.thicknessUv(i)).x * mat(TranslucencyIntensity),
                                      mat(TranslucencyMinimumBrightness)));
        return d4Sample(tex11, L.colorUv(i)).rgb * strength;
    }
    public override static bool on(D4Interpolants i) { return d4Sample(tex145, i.texcoord9().zw).x > 0.5; }
};
