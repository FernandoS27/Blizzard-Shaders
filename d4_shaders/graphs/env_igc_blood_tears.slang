// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `igc_BLD1140_blood_tears_fx_character_gbuff_lit_pbr` and the `igc_nfn_` tears:
// EnvIgcCharacter's detail maps under blood that frame maps (cut by IGCScalarFrame)
// wear away: where it is not worn, the blood's own normal and colour.

implementing d4_shaders;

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
/// before its tilt), the second blend scaled by rs1 first (and the third by rs2 first
/// when @p rs2First).
struct IgcDetail
{
    float rough;
    float3 normal;
};

/// The detail maps under the masks @p m, the base roughness on @p roughUv.
IgcDetail igcDetailRs1FirstWith(D4Interpolants i, float3 m, float2 uv1, float2 uv2, float2 uv3, float2 normalUv,
                                float2 roughUv, bool rs2First = false)
{
    float r1 = (d4Sample(tex218, uv1).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap1) +
               mat(RoughnessOffsetDetailMap1);
    float r2 = (d4Sample(tex219, uv2).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap2) +
               mat(RoughnessOffsetDetailMap2);
    float r3 = (d4Sample(tex220, uv3).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap3) +
               mat(RoughnessOffsetDetailMap3);
    IgcDetail o;
    o.rough = saturate(((m.r * r1 + m.g * r2) + m.b * r3) + d4Sample(roughness, roughUv).x);

    float3 n = d4UnpackNormal(d4Sample(normal, normalUv).xy);
    float3 d1 = d4UnpackNormal(d4Sample(tex212, uv1).xy);
    float3 d2 = d4UnpackNormal(d4Sample(tex213, uv2).xy);
    float3 d3 = d4UnpackNormal(d4Sample(tex214, uv3).xy);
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
    float2 scaled2 = rs2First ? rs2 * z3 * b2.xy : b2.xy * z3 * rs2;
    float3 b3 = float3(scaled2 + k3 * d3.xy * n2z, n2z * z3);
    o.normal = normalize(b3);
    return o;
}

IgcDetail igcDetailRs1First(D4Interpolants i, float2 maskUv, float2 uv1, float2 uv2, float2 uv3, float2 normalUv)
{
    return igcDetailRs1FirstWith(i, d4Sample(tex54, maskUv).rgb, uv1, uv2, uv3, normalUv, i.texcoord7().xy);
}

D4ActorSurface igcBloodTears(D4Interpolants i, IgcBloodTearsUVs uv)
{
    float t = igcBloodWorn(d4Sample(tex87, uv.frame));
    IgcDetail detail = igcDetailRs1First(i, uv.mask, uv.detail1, uv.detail2, uv.detail3, uv.normal);
    float rough = detail.rough;
    float3 nd = detail.normal;

    // The blood's normal under the worn one, then the overall tilt (its z reassociated
    // as the game's).
    float3 bn = d4UnpackNormal(d4Sample(tex52, uv.bloodNormal).xy);
    float k = mat(IGCOverallNormalIntensity);
    float3 tn = float3(lerp(bn.x, nd.x, t) * k, lerp(bn.y, nd.y, t) * k, ((bn.z - 1.0) + (nd.z - bn.z) * t) * k + 1.0);
    float bloodRough = d4Sample(tex115, uv.bloodRough).x;

    D4ActorSurface s;
    s.albedo = mat(IGCColorTint).xyz * lerp(d4Sample(tex45, uv.bloodColour).rgb, d4Sample(albedo, uv.albedo).rgb, t);
    s.roughness = mat(IGCRoughnessIntensity) *
                  saturate(mat(IGCRoughnessContrast) * ((bloodRough - 0.5) + (rough - bloodRough) * t) + 0.5);
    s.metal = d4Sample(metal, uv.metal).x;
    s.ao = d4Sample(ao, uv.ao).x;
    s.viewNormal = d4TangentToView(tn, i);
    s.emission = 0.0;
    s.visible = true;
    s.alpha = 1.0;
    return s;
}

public struct EnvIgcCharacterBloodTears : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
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
public struct EnvIgcBloodTearsSubsurface : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float4 uv8 = i.texcoord8(), uv13 = i.texcoord13(), uv14 = i.texcoord14(), uv15 = i.texcoord15();
        IgcBloodTearsUVs uv = { uv15.zw, uv15.xy, uv13.xy, uv13.zw, uv14.zw, i.texcoord9().xy, i.texcoord12().zw,
                                i.texcoord12().xy, i.texcoord10().zw, uv8.zw, uv8.xy, i.texcoord11().xy };
        D4ActorSurface s = igcBloodTears(i, uv);
        s.emission = d4Sample(tex86, uv14.xy).x * mat(EmissiveMultiplier);
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = d4Sample(albedo, uv8.zw).w;
        return s;
    }
};

/// The colour map (tex11) at a strength from the thickness map, undithered, where
/// tex145 marks it.
public struct IgcBloodTearsTranslucency : IActorTranslucency
{
    public static float3 color(D4Interpolants i)
    {
        float4 uv14 = i.texcoord14();
        float t = saturate(max(d4Sample(tex104, uv14.xy).x * mat(TranslucencyIntensity),
                               mat(TranslucencyMinimumBrightness)));
        return d4Sample(tex11, uv14.zw).rgb * t;
    }
    public static bool on(D4Interpolants i) { return d4Sample(tex145, i.texcoord9().xy).x > 0.5; }
};

/// IgcBloodTearsTranslucency's maps on EnvIgcBloodTearsSubsurface's sets.
public struct IgcBloodTearsSubsurfaceTranslucency : IActorTranslucency
{
    public static float3 color(D4Interpolants i)
    {
        float t = saturate(max(d4Sample(tex104, i.texcoord9().zw).x * mat(TranslucencyIntensity),
                               mat(TranslucencyMinimumBrightness)));
        return d4Sample(tex11, i.texcoord10().xy).rgb * t;
    }
    public static bool on(D4Interpolants i) { return d4Sample(tex145, i.texcoord11().zw).x > 0.5; }
};

/// `igc_nfn_2080_gbuff_lit_pbr` and `igc_nfn_tears_static_gbuff_lit_pbr`: two frame maps
/// wear the blood; where it holds, the tint is added to the albedo, the normal is steeper
/// and the roughness 0.1. No roughness contrast.
public struct EnvIgcNfnTears : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float4 uv8 = i.texcoord8(), uv9 = i.texcoord9(), uv10 = i.texcoord10(), uv11 = i.texcoord11(),
               uv12 = i.texcoord12(), uv13 = i.texcoord13(), uv14 = i.texcoord14();
        float held = igcFrameCut(d4Sample(tex46, uv14.zw), mat(IGCScalarFrame1));
        float t = clamp((1.0 - held) - igcFrameCut(d4Sample(tex87, uv13.xy), mat(IGCScalarFrame)), 0.0, 1.0);

        float3 m = d4Sample(tex54, uv12.xy).rgb;
        float r1 = (d4Sample(tex218, uv10.zw).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap1) +
                   mat(RoughnessOffsetDetailMap1);
        float r2 = (d4Sample(tex219, uv11.zw).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap2) +
                   mat(RoughnessOffsetDetailMap2);
        float r3 = (d4Sample(tex220, uv12.zw).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap3) +
                   mat(RoughnessOffsetDetailMap3);
        float rough = saturate(((m.r * r1 + m.g * r2) + m.b * r3) + d4Sample(roughness, i.texcoord7().xy).x);

        // The detail blends, the first two scaled by their intensity before their mask.
        float3 n = d4UnpackNormal(d4Sample(normal, uv10.xy).xy);
        float3 d1 = d4UnpackNormal(d4Sample(tex212, uv10.zw).xy);
        float3 d2 = d4UnpackNormal(d4Sample(tex213, uv11.zw).xy);
        float3 d3 = d4UnpackNormal(d4Sample(tex214, uv12.zw).xy);
        float z1 = (d1.z - 1.0) * m.r + 1.0;
        float3 b1 = float3(n.xy * z1 + d1.xy * mat(NormalIntensityDetailMap1) * m.r * n.z, n.z * z1);
        float rs1 = rsqrt(dot(b1, b1));
        float n1z = rs1 * b1.z;
        float z2 = (d2.z - 1.0) * m.g + 1.0;
        float3 b2 = float3(rs1 * z2 * b1.xy + d2.xy * mat(NormalIntensityDetailMap2) * m.g * n1z, n1z * z2);
        float rs2 = rsqrt(dot(b2, b2));
        float n2z = rs2 * b2.z;
        float z3 = (d3.z - 1.0) * m.b + 1.0;
        float k3 = mat(NormalIntensityDetailMap3) * m.b;
        float3 b3 = float3(b2.xy * z3 * rs2 + k3 * d3.xy * n2z, n2z * z3);
        float3 nd = normalize(b3);

        float3 bn = d4UnpackNormal(d4Sample(tex52, uv11.xy).xy);
        float k = mat(IGCOverallNormalIntensity) + (1.0 - t) * 1.29999995;
        float3 tn = float3(lerp(bn.x, nd.x, t) * k, lerp(bn.y, nd.y, t) * k, ((bn.z - 1.0) + (nd.z - bn.z) * t) * k + 1.0);

        D4ActorSurface s;
        s.albedo = d4Sample(albedo, uv8.zw).rgb + mat(IGCColorTint).xyz * (1.0 - t);
        s.roughness = lerp(0.100000001, rough, t);
        s.metal = d4Sample(metal, uv8.xy).x;
        s.ao = d4Sample(ao, uv9.zw).x;
        s.viewNormal = d4TangentToView(tn, i);
        s.emission = 0.0;
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};

/// IgcBloodTearsTranslucency's maps on the tears' sets.
public struct IgcNfnTearsTranslucency : IActorTranslucency
{
    public static float3 color(D4Interpolants i)
    {
        float t = saturate(max(d4Sample(tex104, i.texcoord13().zw).x * mat(TranslucencyIntensity),
                               mat(TranslucencyMinimumBrightness)));
        return d4Sample(tex11, i.texcoord14().xy).rgb * t;
    }
    public static bool on(D4Interpolants i) { return d4Sample(tex145, i.texcoord9().xy).x > 0.5; }
};
