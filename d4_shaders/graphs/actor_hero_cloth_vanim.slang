// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `hero_opaque_alphatest_cloth_vertAnim`: the heroes' fuzzy cloth (HeroCloth), its UV
// sets moved by the vertex animation's interpolants.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The AO in TEXCOORD17's zw beside the normal in 13's; the detail sets in 18, the third
/// set and the dye mask swapped in 19; the emissive map in 15's zw, its colour in 16's xy.
public struct HeroClothVertAnimLayout : IHeroVariant
{
    public static float4 baseUvs(D4Interpolants i) { return i.texcoord12(); }
    public static float4 aoNormalUvs(D4Interpolants i) { return float4(i.texcoord17().zw, i.texcoord13().zw); }
    public static float2 emissiveMaskUv(float4 uv0, D4Interpolants i) { return mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy; }
    public static float frostMask(D4Interpolants i) { return i.texcoord11().z; }
    public static float4 detailUvs(D4Interpolants i) { return i.texcoord18(); }
    public static float4 detailUvs2(D4Interpolants i) { return i.texcoord19().zwxy; }
    public static float4 emissiveUvs(D4Interpolants i) { return float4(i.texcoord15().zw, i.texcoord16().xy); }
    public static float packedMetal(float4 dyeTex) { return dyeTex.z; }
    public static float3 dye(float3 albedo, float3 dyed, float4 dyeTex)
    {
        return lerp(albedo, dyed, mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.y : 1.0);
    }
};
