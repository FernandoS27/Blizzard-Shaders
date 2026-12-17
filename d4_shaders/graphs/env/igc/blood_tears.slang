// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `igc_BLD1140_blood_tears_fx_character_gbuff_lit_pbr` and the `igc_nfn_` tears:
// EnvIgcCharacter's detail maps under blood that frame maps (cut by IGCScalarFrame)
// wear away: where it is not worn, the blood's own normal and colour.

#include "prelude.slangh"

/// Where a frame's reveal starts to wear the blood, and how steeply it wears it: not
/// the nearest float to 20 but the game's, one ulp above it.
static const float kFrameCutStart = 0.2;
static const float kFrameCutSlope = asfloat(0x41A00001u);

/// Where a frame map (cut by @p scalar) still holds the blood, 1 to 0: its reveal past
/// kFrameCutStart, steepened twentyfold.
float igcFrameCut(float4 frame, float scalar)
{
    float worn = (1.0 - frame.x / clamp(scalar, 0.0, 1.0)) * (1.0 - frame.y);
    return clamp(1.0 - (worn - kFrameCutStart) * kFrameCutSlope, 0.0, 1.0);
}

/// How far the blood has worn away, 0 (all blood) to 1.
float igcBloodWorn(float4 frame) { return clamp(1.0 - igcFrameCut(frame, mat(IGCScalarFrame)), 0.0, 1.0); }

/// The UV sets the blood tears' maps sit on: each detail map's roughness and normal
/// share one.
struct IgcBloodTearsUvs
{
    float2 frame, mask, detail1, detail2, detail3, normal, bloodNormal, bloodRough, bloodColour, albedo, metal, ao;
    float2 roughness, emissive, heldFrame, thickness, translucency, translucencyMask;

    /// EnvIgcCharacterBloodTears': the roughness on TEXCOORD7.xy, metal and the albedo
    /// on 8, the translucency's mask and the occlusion on 9, the blood's roughness and
    /// the normal on 10, the first detail and the blood's normal on 11, the second and
    /// the mask on 12, the third and the frame on 13, the thickness and the colour on
    /// 14, the blood's colour on 15.xy.
    static IgcBloodTearsUvs character(Interpolants i)
    {
        IgcBloodTearsUvs u;
        u.roughness = i.texcoord7().xy;
        split(i.texcoord8(), u.metal, u.albedo);
        split(i.texcoord9(), u.translucencyMask, u.ao);
        split(i.texcoord10(), u.bloodRough, u.normal);
        split(i.texcoord11(), u.detail1, u.bloodNormal);
        split(i.texcoord12(), u.detail2, u.mask);
        split(i.texcoord13(), u.detail3, u.frame);
        split(i.texcoord14(), u.thickness, u.translucency);
        u.bloodColour = i.texcoord15().xy;
        return u;
    }

    /// EnvIgcBloodTearsSubsurface's: metal and the albedo on TEXCOORD8, the normal and
    /// the thickness on 9, the colour and the blood's on 10, the occlusion and the
    /// translucency's mask on 11, the blood's roughness and normal on 12, the first and
    /// second details on 13, the emissive and the third on 14, the mask and the frame on 15.
    static IgcBloodTearsUvs subsurface(Interpolants i)
    {
        IgcBloodTearsUvs u;
        u.roughness = i.texcoord7().xy;
        split(i.texcoord8(), u.metal, u.albedo);
        split(i.texcoord9(), u.normal, u.thickness);
        split(i.texcoord10(), u.translucency, u.bloodColour);
        split(i.texcoord11(), u.ao, u.translucencyMask);
        split(i.texcoord12(), u.bloodRough, u.bloodNormal);
        split(i.texcoord13(), u.detail1, u.detail2);
        split(i.texcoord14(), u.emissive, u.detail3);
        split(i.texcoord15(), u.mask, u.frame);
        return u;
    }

    /// EnvIgcNfnTears': metal and the albedo on TEXCOORD8, the translucency's mask and
    /// the occlusion on 9, the normal and each detail with the blood's normal, the mask
    /// and the third on 10-12, the frame and the thickness on 13, the colour and the
    /// held frame on 14.
    static IgcBloodTearsUvs nfn(Interpolants i)
    {
        IgcBloodTearsUvs u;
        u.roughness = i.texcoord7().xy;
        split(i.texcoord8(), u.metal, u.albedo);
        split(i.texcoord9(), u.translucencyMask, u.ao);
        split(i.texcoord10(), u.normal, u.detail1);
        split(i.texcoord11(), u.bloodNormal, u.detail2);
        split(i.texcoord12(), u.mask, u.detail3);
        split(i.texcoord13(), u.frame, u.thickness);
        split(i.texcoord14(), u.translucency, u.heldFrame);
        return u;
    }
};

actor::Surface igcBloodTears(Interpolants i, IgcBloodTearsUvs uv)
{
    float worn = igcBloodWorn(sampleMap(env::frameMap, uv.frame));
    IgcDetail detail = igcDetailRs1First(i, uv.mask, uv.detail1, uv.detail2, uv.detail3, uv.normal, uv.roughness);
    float rough = detail.rough;
    float3 detailN = detail.normal;

    // The blood's normal under the worn one, then the overall tilt (its z reassociated
    // as the game's).
    float3 bloodN = unpackNormal(sampleMap(env::bloodNormalMap, uv.bloodNormal).xy);
    float tilt = mat(IGCOverallNormalIntensity);
    float3 tilted = float3(lerp(bloodN.x, detailN.x, worn) * tilt, lerp(bloodN.y, detailN.y, worn) * tilt,
                           ((bloodN.z - 1.0) + (detailN.z - bloodN.z) * worn) * tilt + 1.0);
    float bloodRough = sampleMap(env::bloodRoughnessMap, uv.bloodRough).x;

    actor::Surface s;
    s.albedo = mat(IGCColorTint).xyz * lerp(sampleMap(env::bloodColorMap, uv.bloodColour).rgb, sampleMap(albedo, uv.albedo).rgb, worn);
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
        return igcBloodTears(i, IgcBloodTearsUvs.character(i));
    }
};

/// `IGC_NFN_2080_tears_opaque_subsurface_pbr`: the same blood on other sets, with an
/// emissive map, the vertex fade's dither and the albedo's alpha tested.
public struct EnvIgcBloodTearsSubsurface : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        IgcBloodTearsUvs uv = IgcBloodTearsUvs.subsurface(i);
        actor::Surface s = igcBloodTears(i, uv);
        s.emission = sampleMap(emissiveMaskMap, uv.emissive).x * mat(EmissiveMultiplier);
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uv.albedo).w;
        return s;
    }
};

namespace diablo4::env
{
/// The colour map at a strength from the thickness map, undithered.
float3 bloodTearsTranslucency(IgcBloodTearsUvs uv)
{
    float strength = saturate(max(sampleMap(thicknessMap, uv.thickness).x * mat(TranslucencyIntensity),
                                  mat(TranslucencyMinimumBrightness)));
    return sampleMap(translucencyColorMap, uv.translucency).rgb * strength;
}
} // namespace diablo4::env

/// env::bloodTearsTranslucency where subsurfaceMaskMap marks it.
public struct IgcBloodTearsTranslucency : IActorTranslucency
{
    public static float3 color(Interpolants i) { return env::bloodTearsTranslucency(IgcBloodTearsUvs.character(i)); }
    public override static bool on(Interpolants i)
    {
        return sampleMap(subsurfaceMaskMap, IgcBloodTearsUvs.character(i).translucencyMask).x > 0.5;
    }
};

/// IgcBloodTearsTranslucency's maps on EnvIgcBloodTearsSubsurface's sets.
public struct IgcBloodTearsSubsurfaceTranslucency : IActorTranslucency
{
    public static float3 color(Interpolants i) { return env::bloodTearsTranslucency(IgcBloodTearsUvs.subsurface(i)); }
    public override static bool on(Interpolants i)
    {
        return sampleMap(subsurfaceMaskMap, IgcBloodTearsUvs.subsurface(i).translucencyMask).x > 0.5;
    }
};

/// `igc_nfn_2080_gbuff_lit_pbr` and `igc_nfn_tears_static_gbuff_lit_pbr`: two frame maps
/// wear the blood; where it holds, the tint is added to the albedo, the normal is steeper
/// and the roughness kWetRoughness. No roughness contrast.
public struct EnvIgcNfnTears : actor::IGraph
{
    static const float kWetRoughness = 0.1;
    /// How much steeper the normal is where the blood holds.
    static const float kHeldTilt = 1.3;

    public static actor::Surface evaluate(Interpolants i)
    {
        IgcBloodTearsUvs uv = IgcBloodTearsUvs.nfn(i);
        float held = igcFrameCut(sampleMap(env::heldFrameMap, uv.heldFrame), mat(IGCScalarFrame1));
        float worn = clamp((1.0 - held) - igcFrameCut(sampleMap(env::frameMap, uv.frame), mat(IGCScalarFrame)), 0.0, 1.0);

        float3 mask = sampleMap(dyeMaskMap, uv.mask).rgb;
        float rough1 = toSigned(sampleMap(detailRoughnessMap1, uv.detail1).x) * mat(RoughnessIntensityDetailMap1) +
                       mat(RoughnessOffsetDetailMap1);
        float rough2 = toSigned(sampleMap(detailRoughnessMap2, uv.detail2).x) * mat(RoughnessIntensityDetailMap2) +
                       mat(RoughnessOffsetDetailMap2);
        float rough3 = toSigned(sampleMap(detailRoughnessMap3, uv.detail3).x) * mat(RoughnessIntensityDetailMap3) +
                       mat(RoughnessOffsetDetailMap3);
        float rough = saturate(((mask.r * rough1 + mask.g * rough2) + mask.b * rough3) + sampleMap(roughness, uv.roughness).x);

        // The detail blends, the first two scaled by their intensity before their mask.
        float3 n = unpackNormal(sampleMap(normal, uv.normal).xy);
        float3 detail1 = unpackNormal(sampleMap(detailNormalMap1, uv.detail1).xy);
        float3 detail2 = unpackNormal(sampleMap(detailNormalMap2, uv.detail2).xy);
        float3 detail3 = unpackNormal(sampleMap(detailNormalMap3, uv.detail3).xy);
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

        float3 bloodN = unpackNormal(sampleMap(env::bloodNormalMap, uv.bloodNormal).xy);
        float tilt = mat(IGCOverallNormalIntensity) + (1.0 - worn) * kHeldTilt;
        float3 tilted = float3(lerp(bloodN.x, detailN.x, worn) * tilt, lerp(bloodN.y, detailN.y, worn) * tilt,
                               ((bloodN.z - 1.0) + (detailN.z - bloodN.z) * worn) * tilt + 1.0);

        actor::Surface s;
        s.albedo = sampleMap(albedo, uv.albedo).rgb + mat(IGCColorTint).xyz * (1.0 - worn);
        s.roughness = lerp(kWetRoughness, rough, worn);
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = sampleMap(ao, uv.ao).x;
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
    public static float3 color(Interpolants i) { return env::bloodTearsTranslucency(IgcBloodTearsUvs.nfn(i)); }
    public override static bool on(Interpolants i)
    {
        return sampleMap(subsurfaceMaskMap, IgcBloodTearsUvs.nfn(i).translucencyMask).x > 0.5;
    }
};
