// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The cinematics' detail layers and roughness, shared with the characters.

#include "prelude.slangh"

namespace diablo4::env
{
/// The blue noise's dither on a thickness: its base and its scale.
static const float kThicknessNoiseBase = 0.03;
static const float kThicknessNoiseScale = 0.12;
/// The bounds IGCScalarFrame is clamped to before it divides the frame.
static const float kFrameScalarMin = 0.01, kFrameScalarMax = 1.1;
/// What an erode darkens the albedo by: just short of -8, the game's.
static const float kErodeDarkening = asfloat(0xC0FFFFFFu);

/// @p normal's tilt scaled by @p scale.
float3 igcTilt(float3 normal, float scale)
{
    return float3(normal.x * scale, normal.y * scale, (normal.z - 1.0) * scale + 1.0);
}

/// A roughness's contrast about 0.5, then its level.
float igcContrast(float roughness)
{
    return mat(IGCRoughnessIntensity) * saturate(mat(IGCRoughnessContrast) * (roughness - 0.5) + 0.5);
}
} // namespace diablo4::env

/// EnvIgcCharacter's detail roughness (before its contrast) and normal (normalised,
/// before its tilt), the second blend scaled by invLen1 first (and the third by invLen2 first
/// when @p rs2First).
struct IgcDetail
{
    float rough;
    float3 normal;
};

/// The detail maps under the masks @p masks, the base roughness on @p roughUv.
IgcDetail igcDetailRs1FirstWith(Interpolants i, float3 masks, float2 uv1, float2 uv2, float2 uv3, float2 normalUv,
                                float2 roughUv, bool rs2First = false)
{
    float rough1 = toSigned(sampleMap(detailRoughnessMap1, uv1).x) * mat(RoughnessIntensityDetailMap1) +
                   mat(RoughnessOffsetDetailMap1);
    float rough2 = toSigned(sampleMap(detailRoughnessMap2, uv2).x) * mat(RoughnessIntensityDetailMap2) +
                   mat(RoughnessOffsetDetailMap2);
    float rough3 = toSigned(sampleMap(detailRoughnessMap3, uv3).x) * mat(RoughnessIntensityDetailMap3) +
                   mat(RoughnessOffsetDetailMap3);
    IgcDetail o;
    o.rough = saturate(((masks.r * rough1 + masks.g * rough2) + masks.b * rough3) + sampleMap(roughness, roughUv).x);

    float3 n = unpackNormal(sampleMap(normal, normalUv).xy);
    float3 detail1 = unpackNormal(sampleMap(detailNormalMap1, uv1).xy);
    float3 detail2 = unpackNormal(sampleMap(detailNormalMap2, uv2).xy);
    float3 detail3 = unpackNormal(sampleMap(detailNormalMap3, uv3).xy);
    float detailZ1 = (detail1.z - 1.0) * masks.r + 1.0;
    float strength1 = mat(NormalIntensityDetailMap1) * masks.r;
    float3 over1 = float3(n.xy * detailZ1 + strength1 * detail1.xy * n.z, n.z * detailZ1);
    float invLen1 = rsqrt(dot(over1, over1));
    float overZ1 = invLen1 * over1.z;
    float detailZ2 = (detail2.z - 1.0) * masks.g + 1.0;
    float strength2 = mat(NormalIntensityDetailMap2) * masks.g;
    float3 over2 = float3(invLen1 * detailZ2 * over1.xy + strength2 * detail2.xy * overZ1, overZ1 * detailZ2);
    float invLen2 = rsqrt(dot(over2, over2));
    float overZ2 = invLen2 * over2.z;
    float detailZ3 = (detail3.z - 1.0) * masks.b + 1.0;
    float strength3 = mat(NormalIntensityDetailMap3) * masks.b;
    float2 scaled2 = rs2First ? invLen2 * detailZ3 * over2.xy : over2.xy * detailZ3 * invLen2;
    float3 over3 = float3(scaled2 + strength3 * detail3.xy * overZ2, overZ2 * detailZ3);
    o.normal = normalize(over3);
    return o;
}

IgcDetail igcDetailRs1First(Interpolants i, float2 maskUv, float2 uv1, float2 uv2, float2 uv3, float2 normalUv,
                            float2 roughUv)
{
    return igcDetailRs1FirstWith(i, sampleMap(dyeMaskMap, maskUv).rgb, uv1, uv2, uv3, normalUv, roughUv);
}

/// An IGC program's sets. Every one reads its roughness on TEXCOORD7.xy, and the
/// emissive map there or on 8.xy by zSwitchUVsetsEmissive; the rest sit where each
/// program puts them, and a program leaves unset what it does not read.
public struct IgcUvs
{
    public float2 roughness, emissiveSecond;
    public float2 albedo, metal, ao, normal, emissive;
    /// The translucency's thickness, colour and mask; a frame or alpha map's.
    public float2 thickness, translucency, translucencyMask, frame;
    /// The detail maps' mask and three sets.
    public float2 detailMask, detail1, detail2, detail3;
    /// A dissolve map's; a second albedo, normal and roughness that IGCColorLerp mixes in;
    /// a glow's mask and its edge; three separate masks.
    public float2 dissolve, secondAlbedo, secondNormal, secondRoughness, glowMask, edge, mask1, mask2, mask3;
    /// The object-space position (TEXCOORD7.xyz) where a program takes it.
    public float3 objectPos;

    public __init(Interpolants i)
    {
        roughness = i.texcoord7().xy;
        emissiveSecond = i.texcoord8().xy;
    }

    /// The emissive map's UV by zSwitchUVsetsEmissive.
    public float2 switchedEmissive() { return mat(ZSwitchUVsetsEmissive) == UvSet.Second ? emissiveSecond : roughness; }

    /// EnvIgc's: metal and the albedo on TEXCOORD8, the occlusion and the translucency's
    /// mask on 9, the normal and the emissive on 10, the translucency on 11.
    public static IgcUvs standard(Interpolants i)
    {
        IgcUvs u = IgcUvs(i);
        split(i.texcoord8(), u.metal, u.albedo);
        split(i.texcoord9(), u.ao, u.translucencyMask);
        split(i.texcoord10(), u.normal, u.emissive);
        split(i.texcoord11(), u.thickness, u.translucency);
        return u;
    }

    /// `_LSC_2080`'s: its vertex animation's sets push the albedo's, the emissive's
    /// and the translucency's up.
    public static IgcUvs animated(Interpolants i)
    {
        IgcUvs u = IgcUvs(i);
        split(i.texcoord8(), u.metal, u.translucencyMask);
        split(i.texcoord9(), u.ao, u.albedo);
        u.normal = i.texcoord10().xy;
        u.emissive = i.texcoord12().zw;
        split(i.texcoord13(), u.thickness, u.translucency);
        return u;
    }

    /// The HSV program's: the albedo and the translucency's mask swap with the occlusion.
    public static IgcUvs hsv(Interpolants i)
    {
        IgcUvs u = IgcUvs(i);
        split(i.texcoord8(), u.metal, u.ao);
        split(i.texcoord9(), u.translucencyMask, u.albedo);
        split(i.texcoord10(), u.normal, u.emissive);
        split(i.texcoord11(), u.thickness, u.translucency);
        return u;
    }

    /// The actors': metal and the albedo on TEXCOORD9, the occlusion and the normal on 10.
    public static IgcUvs actor(Interpolants i)
    {
        IgcUvs u = IgcUvs(i);
        split(i.texcoord9(), u.metal, u.albedo);
        split(i.texcoord10(), u.ao, u.normal);
        return u;
    }

    /// The emissive actors': metal and the occlusion on TEXCOORD9, the albedo and the
    /// normal on 10.
    public static IgcUvs actorEmissive(Interpolants i)
    {
        IgcUvs u = IgcUvs(i);
        split(i.texcoord9(), u.metal, u.ao);
        split(i.texcoord10(), u.albedo, u.normal);
        return u;
    }

    /// The subsurface actors': as the emissive ones but the translucency's mask on
    /// 10.zw and the normal on 11.xy; then the thickness and the colour, or with
    /// @p alphaMap an alpha map first.
    public static IgcUvs actorSubsurface(Interpolants i, bool alphaMap)
    {
        IgcUvs u = IgcUvs(i);
        split(i.texcoord9(), u.metal, u.ao);
        split(i.texcoord10(), u.albedo, u.translucencyMask);
        u.normal = i.texcoord11().xy;
        if (alphaMap)
        {
            u.frame = i.texcoord11().zw;
            split(i.texcoord12(), u.thickness, u.translucency);
        }
        else
        {
            u.thickness = i.texcoord11().zw;
            u.translucency = i.texcoord12().xy;
        }
        return u;
    }

    /// The burning actors' from @p set0: metal and the occlusion, the translucency's
    /// mask and the albedo, the normal and the frame, the thickness and the colour.
    public static IgcUvs ember(Interpolants i, float4 set0, float4 set1, float4 set2, float4 set3)
    {
        IgcUvs u = IgcUvs(i);
        split(set0, u.metal, u.ao);
        split(set1, u.translucencyMask, u.albedo);
        split(set2, u.normal, u.frame);
        split(set3, u.thickness, u.translucency);
        return u;
    }
    public static IgcUvs emberAt8(Interpolants i) { return ember(i, i.texcoord8(), i.texcoord9(), i.texcoord10(), i.texcoord11()); }
    public static IgcUvs emberAt9(Interpolants i) { return ember(i, i.texcoord9(), i.texcoord10(), i.texcoord11(), i.texcoord12()); }

    /// EnvIgcCharacter's: metal and the translucency's mask on TEXCOORD8, the occlusion
    /// and the albedo on 9, the normal and the first detail on 10, the second and the
    /// mask on 11, the third and the thickness on 12, the colour on 13.xy.
    public static IgcUvs character(Interpolants i)
    {
        IgcUvs u = IgcUvs(i);
        split(i.texcoord8(), u.metal, u.translucencyMask);
        split(i.texcoord9(), u.ao, u.albedo);
        split(i.texcoord10(), u.normal, u.detail1);
        split(i.texcoord11(), u.detail2, u.detailMask);
        split(i.texcoord12(), u.detail3, u.thickness);
        u.translucency = i.texcoord13().xy;
        return u;
    }

    /// The two-sided characters': metal and the translucency's mask on TEXCOORD9, the
    /// albedo and the occlusion on 10, the normal and the details as EnvIgcCharacter's
    /// one set up; then the thickness and the colour, or with @p alphaMap an alpha map first.
    public static IgcUvs characterSides(Interpolants i, bool alphaMap)
    {
        IgcUvs u = IgcUvs(i);
        split(i.texcoord9(), u.metal, u.translucencyMask);
        split(i.texcoord10(), u.albedo, u.ao);
        split(i.texcoord11(), u.normal, u.detail1);
        split(i.texcoord12(), u.detail2, u.detailMask);
        u.detail3 = i.texcoord13().xy;
        if (alphaMap)
        {
            u.frame = i.texcoord13().zw;
            split(i.texcoord14(), u.thickness, u.translucency);
        }
        else
        {
            u.thickness = i.texcoord13().zw;
            u.translucency = i.texcoord14().xy;
        }
        return u;
    }

    /// The vat characters' from @p set0: metal and the albedo, the translucency's mask
    /// and the occlusion, the normal and the first detail, the second and the mask, the
    /// third and the frame, the thickness and the colour.
    public static IgcUvs characterVat(Interpolants i, float4 set0, float4 set1, float4 set2, float4 set3, float4 set4,
                                      float4 set5)
    {
        IgcUvs u = IgcUvs(i);
        split(set0, u.metal, u.albedo);
        split(set1, u.translucencyMask, u.ao);
        split(set2, u.normal, u.detail1);
        split(set3, u.detail2, u.detailMask);
        split(set4, u.detail3, u.frame);
        split(set5, u.thickness, u.translucency);
        return u;
    }
    public static IgcUvs characterVatAt8(Interpolants i)
    {
        return characterVat(i, i.texcoord8(), i.texcoord9(), i.texcoord10(), i.texcoord11(), i.texcoord12(), i.texcoord13());
    }
    public static IgcUvs characterVatAt9(Interpolants i)
    {
        return characterVat(i, i.texcoord9(), i.texcoord10(), i.texcoord11(), i.texcoord12(), i.texcoord13(), i.texcoord14());
    }
    /// The erode's mask (`_erode_mask`), past the vat sets from TEXCOORD8.
    public static float2 erodeMask(Interpolants i) { return i.texcoord14().xy; }

    /// The detailed props': metal and the occlusion on TEXCOORD9, the albedo and the
    /// normal on 10, the first and second details on 11, the mask and the third on 12.
    public static IgcUvs propDetail(Interpolants i)
    {
        IgcUvs u = IgcUvs(i);
        split(i.texcoord9(), u.metal, u.ao);
        split(i.texcoord10(), u.albedo, u.normal);
        split(i.texcoord11(), u.detail1, u.detail2);
        split(i.texcoord12(), u.detailMask, u.detail3);
        return u;
    }

    /// The dissolving shield wing's: the roughness on TEXCOORD9.xy, metal and the occlusion
    /// on 10, the translucency's mask and the albedo on 11, the normal and the dissolve on
    /// 12, the emissive and the thickness on 13, the colour on 14.xy.
    public static IgcUvs dissolveShieldWing(Interpolants i)
    {
        IgcUvs u = IgcUvs(i);
        u.roughness = i.texcoord9().xy;
        split(i.texcoord10(), u.metal, u.ao);
        split(i.texcoord11(), u.translucencyMask, u.albedo);
        split(i.texcoord12(), u.normal, u.dissolve);
        split(i.texcoord13(), u.emissive, u.thickness);
        u.translucency = i.texcoord14().xy;
        return u;
    }

    /// The dissolving daggers': the roughness (and the emissive's first set) on
    /// TEXCOORD9.xy, the emissive's second on 10.xy, the rest one set up from the
    /// shield wing's with the thickness and the colour on 14.
    public static IgcUvs dissolveDaggers(Interpolants i)
    {
        IgcUvs u = IgcUvs(i);
        u.roughness = i.texcoord9().xy;
        u.emissiveSecond = i.texcoord10().xy;
        split(i.texcoord11(), u.metal, u.ao);
        split(i.texcoord12(), u.translucencyMask, u.albedo);
        split(i.texcoord13(), u.normal, u.dissolve);
        split(i.texcoord14(), u.thickness, u.translucency);
        return u;
    }

    /// The lerped program's: metal and the second normal on TEXCOORD8, the albedo and the
    /// second roughness on 9, the translucency's mask and the occlusion on 10, the normal
    /// and the thickness on 11, the colour and the second albedo on 12.
    public static IgcUvs lerped(Interpolants i)
    {
        IgcUvs u = IgcUvs(i);
        split(i.texcoord8(), u.metal, u.secondNormal);
        split(i.texcoord9(), u.albedo, u.secondRoughness);
        split(i.texcoord10(), u.translucencyMask, u.ao);
        split(i.texcoord11(), u.normal, u.thickness);
        split(i.texcoord12(), u.translucency, u.secondAlbedo);
        return u;
    }

    /// The snow's: the albedo, the occlusion and the normal on TEXCOORD7-9.xy, each with a
    /// mask beside it; the three details and the roughness on 10 and 11.
    public static IgcUvs snow(Interpolants i)
    {
        IgcUvs u = IgcUvs(i);
        split(i.texcoord7(), u.albedo, u.mask1);
        split(i.texcoord8(), u.ao, u.mask2);
        split(i.texcoord9(), u.normal, u.mask3);
        split(i.texcoord10(), u.detail1, u.detail2);
        split(i.texcoord11(), u.detail3, u.roughness);
        return u;
    }

    /// Neyrelle's subsurface program's: the object's position on TEXCOORD7, the roughness
    /// on 8.xy, metal and the translucency's mask on 9, the albedo and the occlusion on 10,
    /// the second normal and the normal on 11, the thickness and the edge on 12, the glow's
    /// mask and the second albedo on 13, the colour on 14.xy.
    public static IgcUvs neyrelleSubsurface(Interpolants i)
    {
        IgcUvs u = IgcUvs(i);
        u.objectPos = i.texcoord7().xyz;
        u.roughness = i.texcoord8().xy;
        split(i.texcoord9(), u.metal, u.translucencyMask);
        split(i.texcoord10(), u.albedo, u.ao);
        split(i.texcoord11(), u.secondNormal, u.normal);
        split(i.texcoord12(), u.thickness, u.edge);
        split(i.texcoord13(), u.glowMask, u.secondAlbedo);
        u.translucency = i.texcoord14().xy;
        return u;
    }

    /// Neyrelle's character's: the object's position on TEXCOORD7, the roughness on 8.xy,
    /// metal and the albedo on 9, the translucency's mask and the occlusion on 10, the
    /// normal and the second on 11, the first and second details on 12, the mask and the
    /// third on 13, the thickness and the edge on 14, the glow's mask and the second
    /// albedo on 15, the colour on 16.xy.
    public static IgcUvs neyrelleCharacter(Interpolants i)
    {
        IgcUvs u = IgcUvs(i);
        u.objectPos = i.texcoord7().xyz;
        u.roughness = i.texcoord8().xy;
        split(i.texcoord9(), u.metal, u.albedo);
        split(i.texcoord10(), u.translucencyMask, u.ao);
        split(i.texcoord11(), u.normal, u.secondNormal);
        split(i.texcoord12(), u.detail1, u.detail2);
        split(i.texcoord13(), u.detailMask, u.detail3);
        split(i.texcoord14(), u.thickness, u.edge);
        split(i.texcoord15(), u.glowMask, u.secondAlbedo);
        u.translucency = i.texcoord16().xy;
        return u;
    }

    /// The burning sleeve's: metal and the frame on TEXCOORD8, the albedo and the
    /// occlusion on 9, the normal on 10.xy.
    public static IgcUvs sleeveBurn(Interpolants i)
    {
        IgcUvs u = IgcUvs(i);
        split(i.texcoord8(), u.metal, u.frame);
        split(i.texcoord9(), u.albedo, u.ao);
        u.normal = i.texcoord10().xy;
        return u;
    }
};
