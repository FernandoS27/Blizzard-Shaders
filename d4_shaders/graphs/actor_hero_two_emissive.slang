// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' `_twoEmissive` surfaces: two emissive masks blended, and no emissive
// colour over the albedo.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// Metal and albedo on 11, AO and the normal on 12, the detail sets on 13 and 14 (the
/// dye mask on 14's zw), the two emissive masks on 15; frost on 10's z.
public struct HeroTwoEmissiveLayout : IHeroVariant
{
    public static float4 baseUvs(D4Interpolants i) { return i.texcoord11(); }
    public static float4 aoNormalUvs(D4Interpolants i) { return i.texcoord12(); }
    public static float2 emissiveMaskUv(float4 uv0, D4Interpolants i) { return i.texcoord15().xy; }
    public static float frostMask(D4Interpolants i) { return i.texcoord10().z; }
    public static float4 detailUvs(D4Interpolants i) { return i.texcoord13(); }
    public static float4 detailUvs2(D4Interpolants i) { return i.texcoord14(); }
    public static float4 emissiveUvs(D4Interpolants i) { return float4(i.texcoord15().zw, i.texcoord15().zw); }
    public static float packedMetal(float4 dyeTex) { return dyeTex.z; }
    public static float3 dye(float3 albedo, float3 dyed, float4 dyeTex)
    {
        return lerp(albedo, dyed, mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.y : 1.0);
    }
};

/// The first mask (tex86) and the second (tex202, on the emissive map's UV), each by
/// its multiplier, added or, in blend mode 1, multiplied. Inlined, so the surface's
/// unused emissive map (tex201) leaves no binding behind (WGSL refuses the clash).
public struct HeroEmissiveTwo : IHeroEmissive
{
    [ForceInline] public static float inverse() { return 0.0; }
    [ForceInline] public static float3 color(float2 uv, float4 obj, D4Interpolants i) { return float3(0.0, 0.0, 0.0); }
    [ForceInline] public static float sum(float emissive, float glow, float flash) { return (emissive + glow) + flash; }
    [ForceInline] public static float term(float mask, float emMap, float4 uvE)
    {
        float first = mat(EmissiveMultiplier) * mask;
        float second = d4Sample(tex202, uvE.xy).x * mat(EmissiveMultiplier2);
        return mat(EmissiveBlendMode) == 1.0 ? first * second : first + second;
    }
    [ForceInline] public static float3 lay(float3 base, float3 emColor, float emLerp) { return base; }
};
