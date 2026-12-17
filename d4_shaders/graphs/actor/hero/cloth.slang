// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' cloth (`hero_opaque_cloth`, `hero_opaque_alphatest_cloth` and their
// `_iridescent`, `hero_opaque_cloth_emissiveFlow`): the hero surface with a fuzzy sheen or an iridescence and a flow
// map's anisotropy.

#include "prelude.slangh"
__include "graphs/actor/hero/hero";
/// Where a cloth program reads its flow map.
public interface IHeroFlow
{
    static float2 uv(Interpolants i);
}

/// No UV set feeds the flow map: it is read at its origin.
public struct HeroFlowNone : IHeroFlow
{
    public static float2 uv(Interpolants i) { return float2(0.0, 0.0); }
};

struct HeroFlowSet16Uvs
{
    [ForceInline] static float2 flow(Interpolants i) { return i.texcoord16().xy; }
};

/// The flow map at the emissive map's UV set (`_iridescent`).
public struct HeroFlowSet16 : IHeroFlow
{
    public static float2 uv(Interpolants i) { return HeroFlowSet16Uvs.flow(i); }
};

/// HeroIridescent's places.
struct HeroIridescentUvs
{
    [ForceInline] static HeroUvs read(Interpolants i)
    {
        HeroUvs uv = HeroUvs(i);
        uv.maps.emissive = i.texcoord16().zw;
        uv.maps.emissiveColor = i.texcoord17().xy;
        return uv;
    }
};

/// `_iridescent`: the flow map takes TEXCOORD16's xy, so the emissive maps move up.
public struct HeroIridescent : IHeroVariant
{
    public override static HeroUvs uvs(Interpolants i) { return HeroIridescentUvs.read(i); }
};

/// HeroEmissiveFlow's places.
struct HeroEmissiveFlowUvs
{
    [ForceInline] static HeroUvs read(Interpolants i)
    {
        HeroUvs uv = HeroUvs(i);
        uv.frostMask = i.texcoord10().z;
        split(i.texcoord11(), uv.maps.metal, uv.maps.albedo);
        split(i.texcoord12(), uv.maps.ao, uv.maps.normal);
        split(i.texcoord13(), uv.detail1, uv.detail2);
        split(i.texcoord14(), uv.detail3, uv.dyeMask);
        split(i.texcoord15(), uv.maps.emissive, uv.emissiveDistortion);
        uv.maps.emissiveColor = i.texcoord16().xy;
        return uv;
    }
};

/// `_emissiveFlow`: the dye mask's and detail sets' UVs one set down, and the emissive
/// mask pushed about by a distortion map.
public struct HeroEmissiveFlow : IHeroVariant
{
    public override static HeroUvs uvs(Interpolants i) { return HeroEmissiveFlowUvs.read(i); }
    public override static float2 emissiveMaskUv(float4 uv0, HeroUvs uv)
    {
        return mat(EmissiveDistortion) * toSigned(sampleMap(actor::emissiveDistortionMap, uv.emissiveDistortion).xy) + uv0.xy;
    }
};

/// What a cloth does to its albedo: from the overlaid albedo, the view direction, the
/// final normal and the tangent-space normal's z.
public interface IHeroClothShading
{
    static float3 albedo(float3 color, float3 viewDir, float3 normal, float tangentZ);
}

public struct HeroClothFuzzy : IHeroClothShading
{
    public static float3 albedo(float3 color, float3 viewDir, float3 normal, float tangentZ)
    {
        return actor::clothFuzz(color, viewDir, normal, mat(FuzzyShadingEffect), mat(FuzzyShadingPower));
    }
};

/// `_iridescent`: a ramp, read by a fresnel that grazing views and bent normals raise,
/// overlaid on the albedo by that fresnel; then darkened face on, without the sheen.
public struct HeroClothIridescent : IHeroClothShading
{
    public static float3 albedo(float3 color, float3 viewDir, float3 normal, float tangentZ)
    {
        float grazing = log2(1.0 - abs(dot(viewDir, normal)));
        float irid = (exp2(grazing * mat(IridescentClothFresnelPower)) * mat(IridescentClothColorBoost)) *
                     powExp2(1.0 - tangentZ, mat(IridescentClothNormalPower));
        float2 rampUv = float2(irid, irid);
        float3 ramp = sampleMapWith(actor::colorRampMap, rampSampler, rampUv).xyz;
        float3 overlay = select(ramp > 0.5, 1.0 - ((1.0 - color) * 2.0) * (1.0 - ramp), (color * 2.0) * ramp);
        return ((mat(FuzzyShadingEffect) - 1.0) * exp2(grazing * mat(FuzzyShadingPower)) + 1.0) * lerp(color, overlay, irid);
    }
};

/// The cloth's kind of hero body: the override colour also laid before the hit flash, then
/// the cloth's albedo (@p S) where the cloth mask and the metal leave it.
public struct HeroBodyCloth<S : IHeroClothShading> : IHeroBodyKind
{
    public static float3 beforeFlash(float3 color, float4 over, float glowBefore)
    {
        return lerp(color, over.xyz, over.w * glowBefore);
    }
    public static float3 albedo(float3 overlaid, float3 viewDir, float3 unitViewNormal, float tangentZ, float metal, float2 uv0)
    {
        float3 fuzzy = S.albedo(overlaid, viewDir, unitViewNormal, tangentZ);
        return lerp(fuzzy, overlaid, saturate((metal + 1.0) - sampleMap(actor::clothMaskMap, uv0).x));
    }
    public static float emission(float emissive, float flash, float glowBefore) { return (flash + glowBefore) + emissive; }
};

/// The hero body as cloth, and its flow map's anisotropy.
public struct HeroCloth<D : IHeroDissolve, L : IHeroVariant, W : IHeroFlow, S : IHeroClothShading> : actor::IAnisoGraph
{
    public static float3 flow(Interpolants i)
    {
        float2 flowXy = toSigned(sampleMap(flowMap, W.uv(i)).xy);
        return float3(flowXy, mat(AnisoFlowMapStrength));
    }

    public static actor::Surface evaluate(Interpolants i) { return HeroBody<D, L, HeroBodyCloth<S>>.evaluate(i); }
};
