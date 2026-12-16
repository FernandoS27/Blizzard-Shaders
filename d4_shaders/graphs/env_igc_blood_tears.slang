// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `igc_BLD1140_blood_tears_fx_character_gbuff_lit_pbr` and the `igc_nfn_` tears:
// EnvIgcCharacter's detail maps under blood that frame maps (cut by IGCScalarFrame)
// wear away: where it is not worn, the blood's own normal and colour.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// Where a frame map (cut by @p scalar) still holds the blood, 1 to 0: its reveal past
/// 0.2, steepened twentyfold.
float igcFrameCut(float4 frame, float scalar)
{
    float worn = (1.0 - frame.x / clamp(scalar, 0.0, 1.0)) * (1.0 - frame.y);
    // Not the nearest float to 20: the game's, one ulp above it.
    return clamp(1.0 - (worn - 0.200000003) * asfloat(0x41A00001u), 0.0, 1.0);
}

/// How far the blood has worn away, 0 (all blood) to 1.
float igcBloodWorn(float4 frame) { return clamp(1.0 - igcFrameCut(frame, mat(IGCScalarFrame)), 0.0, 1.0); }

/// The UV sets EnvIgcCharacterBloodTears' maps sit on: each detail map's roughness and
/// normal share one.
struct IgcBloodTearsUVs
{
    float2 frame, mask, detail1, detail2, detail3, normal, bloodNormal, bloodRough, bloodColour, albedo, metal, ao;
};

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
    float rough1 = (sampleMap(tex218, uv1).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap1) +
                   mat(RoughnessOffsetDetailMap1);
    float rough2 = (sampleMap(tex219, uv2).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap2) +
                   mat(RoughnessOffsetDetailMap2);
    float rough3 = (sampleMap(tex220, uv3).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap3) +
                   mat(RoughnessOffsetDetailMap3);
    IgcDetail o;
    o.rough = saturate(((masks.r * rough1 + masks.g * rough2) + masks.b * rough3) + sampleMap(roughness, roughUv).x);

    float3 n = unpackNormal(sampleMap(normal, normalUv).xy);
    float3 detail1 = unpackNormal(sampleMap(tex212, uv1).xy);
    float3 detail2 = unpackNormal(sampleMap(tex213, uv2).xy);
    float3 detail3 = unpackNormal(sampleMap(tex214, uv3).xy);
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

IgcDetail igcDetailRs1First(Interpolants i, float2 maskUv, float2 uv1, float2 uv2, float2 uv3, float2 normalUv)
{
    return igcDetailRs1FirstWith(i, sampleMap(tex54, maskUv).rgb, uv1, uv2, uv3, normalUv, i.texcoord7().xy);
}

actor::Surface igcBloodTears(Interpolants i, IgcBloodTearsUVs uv)
{
    float worn = igcBloodWorn(sampleMap(tex87, uv.frame));
    IgcDetail detail = igcDetailRs1First(i, uv.mask, uv.detail1, uv.detail2, uv.detail3, uv.normal);
    float rough = detail.rough;
    float3 detailN = detail.normal;

    // The blood's normal under the worn one, then the overall tilt (its z reassociated
    // as the game's).
    float3 bloodN = unpackNormal(sampleMap(tex52, uv.bloodNormal).xy);
    float tilt = mat(IGCOverallNormalIntensity);
    float3 tilted = float3(lerp(bloodN.x, detailN.x, worn) * tilt, lerp(bloodN.y, detailN.y, worn) * tilt,
                           ((bloodN.z - 1.0) + (detailN.z - bloodN.z) * worn) * tilt + 1.0);
    float bloodRough = sampleMap(tex115, uv.bloodRough).x;

    actor::Surface s;
    s.albedo = mat(IGCColorTint).xyz * lerp(sampleMap(tex45, uv.bloodColour).rgb, sampleMap(albedo, uv.albedo).rgb, worn);
    s.roughness = mat(IGCRoughnessIntensity) *
                  saturate(mat(IGCRoughnessContrast) * ((bloodRough - 0.5) + (rough - bloodRough) * worn) + 0.5);
    s.metal = sampleMap(metal, uv.metal).x;
    s.ao = sampleMap(ao, uv.ao).x;
    s.viewNormal = tangentToView(tilted, i);
    s.emission = 0.0;
    s.visible = true;
    s.alpha = 1.0;
    return s;
}

public struct EnvIgcCharacterBloodTears : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float4 uv8 = i.texcoord8(), uv9 = i.texcoord9(), uv10 = i.texcoord10(), uv11 = i.texcoord11(),
               uv12 = i.texcoord12(), uv13 = i.texcoord13();
        IgcBloodTearsUVs uv = { uv13.zw, uv12.zw, uv11.xy, uv12.xy, uv13.xy, uv10.zw, uv11.zw, uv10.xy,
                                i.texcoord15().xy, uv8.zw, uv8.xy, uv9.zw };
        return igcBloodTears(i, uv);
    }
};

/// `IGC_NFN_2080_tears_opaque_subsurface_pbr`: the same blood on other sets, with an
/// emissive map, the vertex fade's dither and the albedo's alpha tested.
public struct EnvIgcBloodTearsSubsurface : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float4 uv8 = i.texcoord8(), uv13 = i.texcoord13(), uv14 = i.texcoord14(), uv15 = i.texcoord15();
        IgcBloodTearsUVs uv = { uv15.zw, uv15.xy, uv13.xy, uv13.zw, uv14.zw, i.texcoord9().xy, i.texcoord12().zw,
                                i.texcoord12().xy, i.texcoord10().zw, uv8.zw, uv8.xy, i.texcoord11().xy };
        actor::Surface s = igcBloodTears(i, uv);
        s.emission = sampleMap(tex86, uv14.xy).x * mat(EmissiveMultiplier);
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uv8.zw).w;
        return s;
    }
};

/// The colour map (tex11) at a strength from the thickness map, undithered, where
/// tex145 marks it.
public struct IgcBloodTearsTranslucency : IActorTranslucency
{
    public static float3 color(Interpolants i)
    {
        float4 uv14 = i.texcoord14();
        float strength = saturate(max(sampleMap(tex104, uv14.xy).x * mat(TranslucencyIntensity),
                                      mat(TranslucencyMinimumBrightness)));
        return sampleMap(tex11, uv14.zw).rgb * strength;
    }
    public override static bool on(Interpolants i) { return sampleMap(tex145, i.texcoord9().xy).x > 0.5; }
};

/// IgcBloodTearsTranslucency's maps on EnvIgcBloodTearsSubsurface's sets.
public struct IgcBloodTearsSubsurfaceTranslucency : IActorTranslucency
{
    public static float3 color(Interpolants i)
    {
        float strength = saturate(max(sampleMap(tex104, i.texcoord9().zw).x * mat(TranslucencyIntensity),
                                      mat(TranslucencyMinimumBrightness)));
        return sampleMap(tex11, i.texcoord10().xy).rgb * strength;
    }
    public override static bool on(Interpolants i) { return sampleMap(tex145, i.texcoord11().zw).x > 0.5; }
};

/// `igc_nfn_2080_gbuff_lit_pbr` and `igc_nfn_tears_static_gbuff_lit_pbr`: two frame maps
/// wear the blood; where it holds, the tint is added to the albedo, the normal is steeper
/// and the roughness 0.1. No roughness contrast.
public struct EnvIgcNfnTears : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float4 uv8 = i.texcoord8(), uv9 = i.texcoord9(), uv10 = i.texcoord10(), uv11 = i.texcoord11(),
               uv12 = i.texcoord12(), uv13 = i.texcoord13(), uv14 = i.texcoord14();
        float held = igcFrameCut(sampleMap(tex46, uv14.zw), mat(IGCScalarFrame1));
        float worn = clamp((1.0 - held) - igcFrameCut(sampleMap(tex87, uv13.xy), mat(IGCScalarFrame)), 0.0, 1.0);

        float3 mask = sampleMap(tex54, uv12.xy).rgb;
        float rough1 = (sampleMap(tex218, uv10.zw).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap1) +
                       mat(RoughnessOffsetDetailMap1);
        float rough2 = (sampleMap(tex219, uv11.zw).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap2) +
                       mat(RoughnessOffsetDetailMap2);
        float rough3 = (sampleMap(tex220, uv12.zw).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap3) +
                       mat(RoughnessOffsetDetailMap3);
        float rough = saturate(((mask.r * rough1 + mask.g * rough2) + mask.b * rough3) + sampleMap(roughness, i.texcoord7().xy).x);

        // The detail blends, the first two scaled by their intensity before their mask.
        float3 n = unpackNormal(sampleMap(normal, uv10.xy).xy);
        float3 detail1 = unpackNormal(sampleMap(tex212, uv10.zw).xy);
        float3 detail2 = unpackNormal(sampleMap(tex213, uv11.zw).xy);
        float3 detail3 = unpackNormal(sampleMap(tex214, uv12.zw).xy);
        float detailZ1 = (detail1.z - 1.0) * mask.r + 1.0;
        float3 over1 = float3(n.xy * detailZ1 + detail1.xy * mat(NormalIntensityDetailMap1) * mask.r * n.z, n.z * detailZ1);
        float invLen1 = rsqrt(dot(over1, over1));
        float overZ1 = invLen1 * over1.z;
        float detailZ2 = (detail2.z - 1.0) * mask.g + 1.0;
        float3 over2 = float3(invLen1 * detailZ2 * over1.xy + detail2.xy * mat(NormalIntensityDetailMap2) * mask.g * overZ1,
                              overZ1 * detailZ2);
        float invLen2 = rsqrt(dot(over2, over2));
        float overZ2 = invLen2 * over2.z;
        float detailZ3 = (detail3.z - 1.0) * mask.b + 1.0;
        float strength3 = mat(NormalIntensityDetailMap3) * mask.b;
        float3 over3 = float3(over2.xy * detailZ3 * invLen2 + strength3 * detail3.xy * overZ2, overZ2 * detailZ3);
        float3 detailN = normalize(over3);

        float3 bloodN = unpackNormal(sampleMap(tex52, uv11.xy).xy);
        float tilt = mat(IGCOverallNormalIntensity) + (1.0 - worn) * 1.29999995;
        float3 tilted = float3(lerp(bloodN.x, detailN.x, worn) * tilt, lerp(bloodN.y, detailN.y, worn) * tilt,
                               ((bloodN.z - 1.0) + (detailN.z - bloodN.z) * worn) * tilt + 1.0);

        actor::Surface s;
        s.albedo = sampleMap(albedo, uv8.zw).rgb + mat(IGCColorTint).xyz * (1.0 - worn);
        s.roughness = lerp(0.100000001, rough, worn);
        s.metal = sampleMap(metal, uv8.xy).x;
        s.ao = sampleMap(ao, uv9.zw).x;
        s.viewNormal = tangentToView(tilted, i);
        s.emission = 0.0;
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};

/// IgcBloodTearsTranslucency's maps on the tears' sets.
public struct IgcNfnTearsTranslucency : IActorTranslucency
{
    public static float3 color(Interpolants i)
    {
        float strength = saturate(max(sampleMap(tex104, i.texcoord13().zw).x * mat(TranslucencyIntensity),
                                      mat(TranslucencyMinimumBrightness)));
        return sampleMap(tex11, i.texcoord14().xy).rgb * strength;
    }
    public override static bool on(Interpolants i) { return sampleMap(tex145, i.texcoord9().xy).x > 0.5; }
};
