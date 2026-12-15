// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' flowing blood on cloth (`hero_opaque_cloth_bloodFlow` and its alpha
// test): the blood flow surface with the cloth's fuzzy sheen and a flow map's
// anisotropy.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// Metal and albedo on TEXCOORD12, the normal and the emissive map on 13, the emissive
/// colour on 14's zw, the iridescence mask on 15's xy, AO on 16's xy, the detail sets on
/// 17 and 18's xy (the dye mask on 18's zw); the blood normal scrolls on the first set.
public struct HeroBloodLayoutCloth : IHeroBloodLayout
{
    public static float4 baseUvs(D4Interpolants i) { return i.texcoord12(); }
    public static float4 normalAoUvs(D4Interpolants i) { return float4(i.texcoord13().xy, i.texcoord16().xy); }
    public static float4 detailUvs(D4Interpolants i) { return i.texcoord17(); }
    public static float4 detailUvs2(D4Interpolants i) { return i.texcoord18(); }
    public static float4 emissiveUvs(D4Interpolants i) { return float4(i.texcoord13().zw, i.texcoord14().zw); }
    public static float2 iridescenceMaskUv(D4Interpolants i) { return i.texcoord15().xy; }
    public static float2 emissiveMaskUv(float4 uv0) { return mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy; }
    public static float2 bloodNormalUv(float4 uv0, float scroll) { return float2(uv0.x, scroll + uv0.y); }
};

/// The flow map on TEXCOORD19's xy; the cloth's albedo where the cloth mask and the
/// metal leave it.
public struct HeroClothBloodFlow<D : IHeroDissolve> : ID4ActorAnisoGraph
{
    public static float3 flow(D4Interpolants i)
    {
        float2 f = d4Sample(tex88, i.texcoord19().xy).xy * 2.0 - 1.0;
        return float3(f, mat(AnisoFlowMapStrength));
    }

    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        HeroBloodParts r = HeroBloodFlowBody<D, HeroBloodLayoutCloth>.evaluate(i);
        D4ActorSurface s = r.surface;
        float3 overlaid = s.albedo;
        float3 fuzzy = d4ClothFuzz(overlaid, r.viewDir, normalize(s.viewNormal), mat(FuzzyShadingEffect),
                                   mat(FuzzyShadingPower));
        s.albedo = lerp(fuzzy, overlaid, saturate((s.metal + 1.0) - d4Sample(tex108, i.texcoord8().xy).x));
        s.emission = mad(d4LumaRec709(r.highlight), mat(ChrHighlightFresnelEmissiveMul), (r.flash + r.glow) + r.emissive) /
                         d4Exposure(tex151, exposureSampler) +
                     r.glowFinal;
        return s;
    }
};
