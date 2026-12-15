// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' dithered iridescent cloth (`hero_opaque_cloth_iridescent_dithered`): the
// iridescent cloth without its flow map, its alpha against the frame's blue noise.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// `_iridescent` without the flow map: the emissive maps keep TEXCOORD16.
public struct HeroIridescentNoFlow : IHeroVariant
{
    public static float4 baseUvs(D4Interpolants i) { return i.texcoord12(); }
    public static float4 aoNormalUvs(D4Interpolants i) { return i.texcoord13(); }
    public static float2 emissiveMaskUv(float4 uv0, D4Interpolants i) { return mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy; }
    public static float frostMask(D4Interpolants i) { return i.texcoord11().z; }
    public static float4 detailUvs(D4Interpolants i) { return i.texcoord14(); }
    public static float4 detailUvs2(D4Interpolants i) { return i.texcoord15(); }
    public static float4 emissiveUvs(D4Interpolants i) { return i.texcoord16(); }
    public static float packedMetal(float4 dyeTex) { return dyeTex.z; }
    public static float3 dye(float3 albedo, float3 dyed, float4 dyeTex)
    {
        return lerp(albedo, dyed, mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.y : 1.0);
    }
};

/// A cloth graph drawn without its anisotropy: the flow is never read.
public struct HeroClothNoAniso<G : ID4ActorAnisoGraph> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i) { return G.evaluate(i); }
};
