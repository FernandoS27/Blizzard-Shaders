// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' `_twoEmissive` surfaces: two emissive masks blended, and no emissive
// colour over the albedo.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// Metal and albedo on 11, AO and the normal on 12, the detail sets on 13 and 14 (the
/// dye mask on 14's zw), the two emissive masks on 15; frost on 10's z.
public struct HeroTwoEmissiveLayout : IHeroVariant
{
    public override static float4 baseUvs(Interpolants i) { return i.texcoord11(); }
    public override static float4 aoNormalUvs(Interpolants i) { return i.texcoord12(); }
    public override static float2 emissiveMaskUv(float4 uv0, Interpolants i) { return i.texcoord15().xy; }
    public override static float frostMask(Interpolants i) { return i.texcoord10().z; }
    public override static float4 detailUvs(Interpolants i) { return i.texcoord13(); }
    public override static float4 detailUvs2(Interpolants i) { return i.texcoord14(); }
    public override static float4 emissiveUvs(Interpolants i) { return float4(i.texcoord15().zw, i.texcoord15().zw); }
};

/// The first mask (tex86) and the second (tex202, on the emissive map's UV), each by
/// its multiplier, added or, in blend mode 1, multiplied. Inlined, so the surface's
/// unused emissive map (tex201) leaves no binding behind (WGSL refuses the clash).
public struct HeroEmissiveTwo : IHeroEmissive
{
    [ForceInline] public static float inverse() { return 0.0; }
    [ForceInline] public static float3 color(float2 uv, float4 obj, Interpolants i) { return float3(0.0, 0.0, 0.0); }
    [ForceInline] public static float term(float mask, float emMap, float4 uvE)
    {
        float first = mat(EmissiveMultiplier) * mask;
        float second = sampleMap(tex202, uvE.xy).x * mat(EmissiveMultiplier2);
        return mat(EmissiveBlendMode) == MaskBlend.Multiply ? first * second : first + second;
    }
    [ForceInline] public static float3 lay(float3 base, float3 emColor, float emLerp) { return base; }
};
